//
//  PlatformHelpers.swift
//  RTSP watcher
//

import SwiftUI

extension View {
    /// Shows the numeric keyboard on iOS; no-op on macOS.
    @ViewBuilder
    func numericKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.numberPad)
        #else
        self
        #endif
    }

    /// Disables auto-capitalization on iOS; no-op on macOS.
    @ViewBuilder
    func noAutocapitalization() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never)
        #else
        self
        #endif
    }
}
