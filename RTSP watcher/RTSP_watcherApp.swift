//
//  RTSP_watcherApp.swift
//  RTSP watcher
//

import SwiftUI

@main
struct RTSP_watcherApp: App {
    @State private var store = CameraStore()
    @State private var panels = PanelState()
    @State private var isShowingSplash = true
    @AppStorage(AppLanguage.storageKey) private var appLanguageRaw = AppLanguage.system.rawValue

    /// The locale for the whole UI: the manual in-app choice, or the OS
    /// language when set to "System".
    private var appLocale: Locale {
        AppLanguage(rawValue: appLanguageRaw)?.localeOverride ?? .autoupdatingCurrent
    }

    init() {
        #if os(macOS)
        // The app is dark-mode only; this covers window chrome, menus,
        // and sheets as well.
        NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        #endif
    }

    var body: some Scene {
        #if os(macOS)
        Window("RTSP Watcher", id: "main") {
            mainContent
        }
        .commands {
            CommandMenu("Cameras") {
                WindowCommandButton("Add Camera…") { panels.isAddingCamera = true }
                    .keyboardShortcut("n", modifiers: .command)
                WindowCommandButton("Manage Cameras…") { panels.isManagingCameras = true }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
                Divider()
                SyncCommandToggle(store: store)
                Divider()
                Picker(selection: $appLanguageRaw) {
                    ForEach(AppLanguage.allCases) { language in
                        Text(language.label).tag(language.rawValue)
                    }
                } label: {
                    Text("Language")
                }
                .pickerStyle(.menu)
                Divider()
                WindowCommandButton("Logs") { panels.isShowingLogs = true }
                    .keyboardShortcut("l", modifiers: .command)
                WindowCommandButton("Impressum") { panels.isShowingImpressum = true }
            }
        }

        MenuBarExtra("RTSP Watcher", systemImage: "video.fill") {
            MenuBarContentView()
                .environment(store)
                .environment(panels)
                .environment(\.locale, appLocale)
        }
        #else
        WindowGroup {
            mainContent
                .preferredColorScheme(.dark)
        }
        #endif
    }

    private var mainContent: some View {
        ZStack {
            // The main view starts underneath the splash so the camera
            // connections warm up while the loading screen is visible.
            ContentView()
                .opacity(isShowingSplash ? 0 : 1)

            if isShowingSplash {
                SplashView()
                    .transition(.opacity)
            }
        }
        .environment(store)
        .environment(panels)
        .environment(\.locale, appLocale)
        .task {
            try? await Task.sleep(for: .seconds(1.8))
            withAnimation(.easeOut(duration: 0.6)) {
                isShowingSplash = false
            }
        }
    }
}

#if os(macOS)

/// A menu bar command that brings the main window to the front before
/// performing its action, so the target sheet is actually visible.
private struct WindowCommandButton: View {
    @Environment(\.openWindow) private var openWindow

    let title: LocalizedStringKey
    let action: () -> Void

    init(_ title: LocalizedStringKey, action: @escaping () -> Void) {
        self.title = title
        self.action = action
    }

    var body: some View {
        Button(title) {
            openWindow(id: "main")
            NSApplication.shared.activate()
            action()
        }
    }
}

/// Menu bar toggle for iCloud camera sync, observing the store so the
/// checkmark stays current.
private struct SyncCommandToggle: View {
    @Bindable var store: CameraStore

    var body: some View {
        Toggle("iCloud Sync", isOn: $store.isSyncEnabled)
    }
}

#endif
