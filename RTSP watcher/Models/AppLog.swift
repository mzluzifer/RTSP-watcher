//
//  AppLog.swift
//  RTSP watcher
//

import Foundation
import Observation

/// In-memory application log, mainly for diagnosing camera connections.
/// Shown to the user via the Logs entry in the three-dots menu.
@Observable
final class AppLog {
    nonisolated struct Entry: Identifiable, Sendable {
        enum Level: Sendable {
            case info
            case error
        }

        let id = UUID()
        let date: Date
        let level: Level
        let message: String
    }

    nonisolated static let shared = AppLog()

    private nonisolated init() {}

    private(set) var entries: [Entry] = []

    /// Keeps memory bounded during long sessions.
    private let maximumEntries = 500

    func clear() {
        entries = []
    }

    /// Safe to call from any thread; entries are appended on the main actor.
    nonisolated func info(_ message: String) {
        append(level: .info, message: message)
    }

    nonisolated func error(_ message: String) {
        append(level: .error, message: message)
    }

    private nonisolated func append(level: Entry.Level, message: String) {
        let entry = Entry(date: Date(), level: level, message: message)
        Task { @MainActor in
            self.entries.append(entry)
            if self.entries.count > self.maximumEntries {
                self.entries.removeFirst(self.entries.count - self.maximumEntries)
            }
        }
    }
}
