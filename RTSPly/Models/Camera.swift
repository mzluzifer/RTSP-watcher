//
//  Camera.swift
//  RTSP watcher
//

import Foundation

/// A configured RTSP camera. The stream URL is assembled from the individual
/// fields in the form rtsp://username:password@host:port/path.
struct Camera: Identifiable, Codable, Hashable {
    var id = UUID()
    var name: String = ""
    var host: String = ""
    var port: Int = 554
    var username: String = ""
    var password: String = ""
    var path: String = ""
    /// Whether this camera participates in iCloud sync. Local-only cameras
    /// never leave the device they were configured on.
    var syncEnabled: Bool = true

    /// The password is deliberately excluded from persistence: CameraStore
    /// keeps it in the Keychain instead of the JSON blob in UserDefaults.
    private enum CodingKeys: String, CodingKey {
        case id, name, host, port, username, path, syncEnabled
    }

    private var trimmedHost: String {
        host.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The stream path with a guaranteed leading slash (or empty).
    var normalizedPath: String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return trimmed.hasPrefix("/") ? trimmed : "/" + trimmed
    }

    /// The full stream URL including credentials,
    /// e.g. rtsp://admin:secret@192.168.1.10:554/stream1
    var streamURL: URL? {
        guard !trimmedHost.isEmpty else { return nil }
        var components = URLComponents()
        components.scheme = "rtsp"
        components.host = trimmedHost
        components.port = port
        if !username.isEmpty { components.user = username }
        if !password.isEmpty { components.password = password }
        components.path = normalizedPath
        return components.url
    }

    /// A URL string safe for display: the password is masked.
    var maskedURLString: String {
        var credentials = ""
        if !username.isEmpty {
            credentials = username + (password.isEmpty ? "" : ":••••") + "@"
        }
        return "rtsp://\(credentials)\(trimmedHost):\(port)\(normalizedPath)"
    }

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? trimmedHost : trimmed
    }

    var isValid: Bool {
        !trimmedHost.isEmpty && (1...65535).contains(port)
    }
}

// In an extension so the memberwise/default initializer stays available.
extension Camera {
    /// Backward-compatible decoding: camera lists persisted before the
    /// per-camera sync flag existed default to syncEnabled = true.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        host = try container.decodeIfPresent(String.self, forKey: .host) ?? ""
        port = try container.decodeIfPresent(Int.self, forKey: .port) ?? 554
        username = try container.decodeIfPresent(String.self, forKey: .username) ?? ""
        path = try container.decodeIfPresent(String.self, forKey: .path) ?? ""
        syncEnabled = try container.decodeIfPresent(Bool.self, forKey: .syncEnabled) ?? true
    }
}
