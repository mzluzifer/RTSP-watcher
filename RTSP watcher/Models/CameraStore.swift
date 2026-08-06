//
//  CameraStore.swift
//  RTSP watcher
//

import Foundation
import Observation

/// Holds the list of configured cameras and persists it across launches
/// and devices.
///
/// Camera settings are stored in the iCloud key-value store (with a local
/// UserDefaults copy as offline fallback); passwords live in the Keychain
/// and travel between devices via iCloud Keychain. Changes made on another
/// device arrive through the key-value store's external-change notification.
@Observable
final class CameraStore {
    private static let storageKey = "cameras.v1"
    private static let syncEnabledKey = "iCloudSyncEnabled"

    var cameras: [Camera] = [] {
        didSet {
            guard !isApplyingRemoteChange else { return }
            persist()
        }
    }

    /// Whether camera settings sync across devices through iCloud.
    /// Turning it on merges the cloud list into the local one and pushes
    /// the result; turning it off leaves the cloud copy untouched.
    var isSyncEnabled: Bool {
        didSet {
            guard oldValue != isSyncEnabled else { return }
            UserDefaults.standard.set(isSyncEnabled, forKey: Self.syncEnabledKey)
            if isSyncEnabled {
                AppLog.shared.info("iCloud sync enabled")
                mergeWithCloud()
            } else {
                AppLog.shared.info("iCloud sync disabled")
            }
        }
    }

    /// Set from the menu bar to ask the main window to expand this camera.
    /// Not persisted; consumed (reset to nil) by ContentView.
    var cameraToPresent: UUID?

    @ObservationIgnored private var isApplyingRemoteChange = false
    @ObservationIgnored private var cloudObserver: (any NSObjectProtocol)?

    init() {
        isSyncEnabled = UserDefaults.standard.object(forKey: Self.syncEnabledKey) as? Bool ?? true
        let cloud = NSUbiquitousKeyValueStore.default
        cloud.synchronize()

        // Prefer the cloud copy; fall back to the local cache (first launch
        // offline, iCloud unavailable, or sync turned off).
        let cloudData = isSyncEnabled ? cloud.data(forKey: Self.storageKey) : nil
        if let data = cloudData
            ?? UserDefaults.standard.data(forKey: Self.storageKey) {
            migrateLegacyPasswords(in: data)
            if let decoded = try? JSONDecoder().decode([Camera].self, from: data) {
                cameras = decoded.map { camera in
                    var camera = camera
                    camera.password = KeychainStore.password(for: camera.id) ?? ""
                    return camera
                }
            }
            // Rewrites both stores so legacy embedded passwords are gone and
            // cloud + local + widgets are in step.
            persist()
        }

        cloudObserver = NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: cloud,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            Task { @MainActor in
                self.applyRemoteChange()
            }
        }
    }

    func add(_ camera: Camera) {
        KeychainStore.setPassword(camera.password, for: camera.id)
        cameras.append(camera)
    }

    func update(_ camera: Camera) {
        guard let index = cameras.firstIndex(where: { $0.id == camera.id }) else { return }
        KeychainStore.setPassword(camera.password, for: camera.id)
        cameras[index] = camera
    }

    func remove(_ camera: Camera) {
        KeychainStore.deletePassword(for: camera.id)
        cameras.removeAll { $0.id == camera.id }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(cameras) else { return }
        UserDefaults.standard.set(data, forKey: Self.storageKey)
        // The cloud copy only carries cameras that opted into syncing;
        // local-only cameras never leave this device.
        if isSyncEnabled,
           let cloudData = try? JSONEncoder().encode(cameras.filter(\.syncEnabled)) {
            let cloud = NSUbiquitousKeyValueStore.default
            cloud.set(cloudData, forKey: Self.storageKey)
            cloud.synchronize()
        }
        WidgetSnapshotWriter.shared.updateCameraList(cameras)
    }

    /// Adopts a camera list that changed on another device.
    private func applyRemoteChange() {
        guard isSyncEnabled else { return }
        guard let data = NSUbiquitousKeyValueStore.default.data(forKey: Self.storageKey),
              let decoded = try? JSONDecoder().decode([Camera].self, from: data) else { return }
        var updated = decoded.map { camera in
            var camera = camera
            camera.password = KeychainStore.password(for: camera.id) ?? ""
            return camera
        }
        // The cloud list is authoritative for synced cameras only; cameras
        // marked local-only on this device are kept as they are.
        for camera in cameras where !camera.syncEnabled
            && !updated.contains(where: { $0.id == camera.id }) {
            updated.append(camera)
        }
        guard updated != cameras else { return }

        isApplyingRemoteChange = true
        cameras = updated
        isApplyingRemoteChange = false

        // Keep the local cache and widgets in step with the merged list.
        if let localData = try? JSONEncoder().encode(cameras) {
            UserDefaults.standard.set(localData, forKey: Self.storageKey)
        }
        WidgetSnapshotWriter.shared.updateCameraList(cameras)
        AppLog.shared.info("Camera list updated from iCloud")
    }

    /// Called when the user turns sync on: adopts cameras that exist in the
    /// cloud but not locally, then pushes the merged list back to iCloud.
    private func mergeWithCloud() {
        let cloud = NSUbiquitousKeyValueStore.default
        cloud.synchronize()
        var merged = cameras
        if let data = cloud.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode([Camera].self, from: data) {
            for remote in decoded where !merged.contains(where: { $0.id == remote.id }) {
                var camera = remote
                camera.password = KeychainStore.password(for: camera.id) ?? ""
                merged.append(camera)
            }
        }
        // Assigning triggers persist(), which uploads the merged list.
        cameras = merged
    }

    /// Earlier versions stored passwords inside the JSON blob. Move them into
    /// the Keychain once; the next persist() writes JSON without passwords.
    private func migrateLegacyPasswords(in data: Data) {
        guard let list = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return }
        for item in list {
            guard let password = item["password"] as? String, !password.isEmpty,
                  let idString = item["id"] as? String,
                  let id = UUID(uuidString: idString) else { continue }
            KeychainStore.setPassword(password, for: id)
        }
    }
}
