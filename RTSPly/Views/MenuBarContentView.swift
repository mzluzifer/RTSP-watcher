//
//  MenuBarContentView.swift
//  RTSP watcher
//

import SwiftUI

#if os(macOS)

/// Contents of the menu bar icon: open the app, jump straight to a camera,
/// or quit.
struct MenuBarContentView: View {
    @Environment(CameraStore.self) private var store
    @Environment(PanelState.self) private var panels
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button("Open RTSP Watcher") {
            openMainWindow()
        }

        if !store.cameras.isEmpty {
            Divider()
            ForEach(store.cameras) { camera in
                Button {
                    store.cameraToPresent = camera.id
                    openMainWindow()
                } label: {
                    Label(camera.displayName, systemImage: "video")
                }
            }
        }

        Divider()

        Button("Add Camera…") {
            panels.isAddingCamera = true
            openMainWindow()
        }
        Button("Manage Cameras…") {
            panels.isManagingCameras = true
            openMainWindow()
        }
        Button("Logs") {
            panels.isShowingLogs = true
            openMainWindow()
        }

        Divider()

        Button("Quit RTSP Watcher") {
            NSApplication.shared.terminate(nil)
        }
        .keyboardShortcut("q")
    }

    private func openMainWindow() {
        openWindow(id: "main")
        NSApplication.shared.activate()
    }
}

#endif
