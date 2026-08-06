//
//  AppLanguage.swift
//  RTSP watcher
//

import Foundation
import SwiftUI

/// The in-app language setting. `system` follows the OS language (the
/// default); the other cases override it for the whole UI.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case german = "de"

    static let storageKey = "appLanguage"

    var id: String { rawValue }

    /// The locale to inject into the SwiftUI environment, or nil to keep
    /// the system's language resolution.
    var localeOverride: Locale? {
        self == .system ? nil : Locale(identifier: rawValue)
    }

    /// Language names are shown in their own language, per Apple's guidance.
    var label: LocalizedStringKey {
        switch self {
        case .system: "System"
        case .english: "English"
        case .german: "Deutsch"
        }
    }
}
