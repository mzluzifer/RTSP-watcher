//
//  KeychainStore.swift
//  RTSPly
//

import Foundation
import Security

/// Stores camera passwords as generic password items in the user's Keychain,
/// keyed by the camera's UUID.
///
/// Items are marked synchronizable, so they follow the user to their other
/// devices via iCloud Keychain (when enabled) — matching the camera list,
/// which syncs through the iCloud key-value store.
nonisolated enum KeychainStore {
    private static let service = "net.bbler.RTSPly.camera-password"

    private static func baseQuery(for id: UUID, synchronizable: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: id.uuidString,
        ]
        // tvOS does not support iCloud Keychain; always use local-only storage.
        #if os(tvOS)
        query[kSecAttrSynchronizable as String] = false
        #else
        query[kSecAttrSynchronizable as String] = synchronizable
        #endif
        return query
    }

    static func setPassword(_ password: String, for id: UUID) {
        guard !password.isEmpty else {
            deletePassword(for: id)
            return
        }
        let data = Data(password.utf8)
        let query = baseQuery(for: id, synchronizable: true)
        let update: [String: Any] = [kSecValueData as String: data]
        let status = SecItemUpdate(query as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            var attributes = query
            attributes[kSecValueData as String] = data
            SecItemAdd(attributes as CFDictionary, nil)
        }
        // Remove any device-only copy left over from before sync support.
        SecItemDelete(baseQuery(for: id, synchronizable: false) as CFDictionary)
    }

    static func password(for id: UUID) -> String? {
        if let password = read(id, synchronizable: true) {
            return password
        }
        // Migrate items created before iCloud sync was enabled.
        if let legacy = read(id, synchronizable: false) {
            setPassword(legacy, for: id)
            return legacy
        }
        return nil
    }

    static func deletePassword(for id: UUID) {
        var query = baseQuery(for: id, synchronizable: false)
        query[kSecAttrSynchronizable as String] = kSecAttrSynchronizableAny
        SecItemDelete(query as CFDictionary)
    }

    private static func read(_ id: UUID, synchronizable: Bool) -> String? {
        var query = baseQuery(for: id, synchronizable: synchronizable)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
