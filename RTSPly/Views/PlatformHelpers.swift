//
//  PlatformHelpers.swift
//  RTSPly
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

    /// Button style for a focusable camera tile: the lifting card effect on
    /// tvOS (so the Siri Remote can focus and select it), plain elsewhere so
    /// the tile fills its frame without extra chrome.
    @ViewBuilder
    func cameraTileButtonStyle() -> some View {
        #if os(tvOS)
        buttonStyle(.card)
        #else
        buttonStyle(.plain)
        #endif
    }
}
