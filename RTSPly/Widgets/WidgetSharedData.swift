//
//  WidgetSharedData.swift
//  RTSPly
//

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
#if !os(tvOS)
import WidgetKit
#endif

/// Constants and file layout of the App Group container shared with the
/// widget extension. Keep in sync with the copy in the RTSPWidget target.
nonisolated enum WidgetSharedData {
    static let appGroupID = "group.net.bbler.RTSPly"
    static let widgetKind = "CameraSnapshotWidget"
    static let metadataFileName = "widget-cameras.json"

    struct Entry: Codable {
        var id: UUID
        var name: String
        var updatedAt: Date?
    }

    static var containerURL: URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    static func snapshotURL(for id: UUID, in container: URL) -> URL {
        container.appendingPathComponent("snapshot-\(id.uuidString).jpg")
    }
}

/// Serializes snapshot JPEGs and camera metadata into the App Group container
/// and asks WidgetKit to refresh, so widgets show recent frames.
///
/// All work happens on a private queue; if the App Group entitlement is
/// missing, every call is a silent no-op.
///
/// `@unchecked Sendable` is safe because all mutable state is only accessed
/// on the private serial queue.
nonisolated final class WidgetSnapshotWriter: @unchecked Sendable {
    static let shared = WidgetSnapshotWriter()

    private let queue = DispatchQueue(label: "widget.snapshot.writer", qos: .utility)
    private var lastWidgetReload = Date.distantPast

    private init() {}

    func updateCameraList(_ cameras: [Camera]) {
        queue.async {
            guard let container = WidgetSharedData.containerURL else { return }
            let existing = self.loadEntries(in: container)
            let entries = cameras.map { camera in
                WidgetSharedData.Entry(id: camera.id,
                                       name: camera.displayName,
                                       updatedAt: existing.first { $0.id == camera.id }?.updatedAt)
            }
            self.saveEntries(entries, in: container)

            // Drop snapshots of cameras that no longer exist.
            let validIDs = Set(cameras.map(\.id))
            for entry in existing where !validIDs.contains(entry.id) {
                try? FileManager.default.removeItem(
                    at: WidgetSharedData.snapshotURL(for: entry.id, in: container))
            }
            self.reloadWidgets(force: true)
        }
    }

    func writeSnapshot(_ image: CGImage, for cameraID: UUID) {
        queue.async {
            guard let container = WidgetSharedData.containerURL else { return }
            let url = WidgetSharedData.snapshotURL(for: cameraID, in: container)
            guard let destination = CGImageDestinationCreateWithURL(
                url as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return }
            let options = [kCGImageDestinationLossyCompressionQuality as String: 0.6]
            CGImageDestinationAddImage(destination, image, options as CFDictionary)
            guard CGImageDestinationFinalize(destination) else { return }

            var entries = self.loadEntries(in: container)
            if let index = entries.firstIndex(where: { $0.id == cameraID }) {
                entries[index].updatedAt = Date()
                self.saveEntries(entries, in: container)
            }
            self.reloadWidgets(force: false)
        }
    }

    private func loadEntries(in container: URL) -> [WidgetSharedData.Entry] {
        let url = container.appendingPathComponent(WidgetSharedData.metadataFileName)
        guard let data = try? Data(contentsOf: url) else { return [] }
        return (try? JSONDecoder().decode([WidgetSharedData.Entry].self, from: data)) ?? []
    }

    private func saveEntries(_ entries: [WidgetSharedData.Entry], in container: URL) {
        let url = container.appendingPathComponent(WidgetSharedData.metadataFileName)
        guard let data = try? JSONEncoder().encode(entries) else { return }
        try? data.write(to: url, options: .atomic)
    }

    /// Widget reloads are budgeted by the system, so routine snapshot writes
    /// only trigger a reload every few minutes.
    private func reloadWidgets(force: Bool) {
        #if !os(tvOS)
        guard force || Date().timeIntervalSince(lastWidgetReload) > 300 else { return }
        lastWidgetReload = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSharedData.widgetKind)
        #endif
    }
}
