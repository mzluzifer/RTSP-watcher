//
//  PanelState.swift
//  RTSP watcher
//

import Observation

/// Presentation flags for the app-wide sheets. Shared between the main
/// view's three-dots menu, the macOS menu bar commands, and the macOS
/// menu bar extra so they can all open the same panels.
@Observable
final class PanelState {
    var isAddingCamera = false
    var isManagingCameras = false
    var isShowingLogs = false
    var isShowingImpressum = false
}
