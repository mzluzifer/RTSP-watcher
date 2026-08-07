//
//  ContentView.swift
//  RTSPly
//

import SwiftUI

/// Main screen: all cameras as live thumbnails in a grid. Clicking a tile
/// expands it to a full-size player. Camera management lives behind the
/// three-dots menu in the toolbar.
struct ContentView: View {
    @Environment(CameraStore.self) private var store
    @Environment(PanelState.self) private var panels

    @State private var sessions: [UUID: RTSPStreamSession] = [:]
    @State private var expandedCamera: Camera?
    @State private var editingCamera: Camera?
    @AppStorage(AppLanguage.storageKey) private var appLanguageRaw = AppLanguage.system.rawValue

    var body: some View {
        mainBody
        #if os(macOS)
            .frame(minWidth: 860, minHeight: 520)
        #endif
    }

    private var mainBody: some View {
        @Bindable var panels = panels
        return NavigationStack {
            content
            #if !os(tvOS)
                .navigationTitle("RTSPly")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) {
                        Menu {
                            primaryMenuItems
                            Divider()
                            secondaryMenuItems
                        } label: {
                            Label("More", systemImage: "ellipsis.circle")
                        }
                        .help("Add or manage cameras")
                    }
                }
            #endif
        }
        #if os(tvOS)
        // While a camera is full-screen, disable the grid behind it so the
        // Siri Remote can't focus background elements through the overlay;
        // focus then falls to the close button inside the overlay.
        .disabled(expandedCamera != nil)
        #endif
        .sheet(isPresented: $panels.isAddingCamera) {
            CameraFormView(title: "Add Camera") { camera in
                store.add(camera)
                syncSessions()
            }
        }
        .sheet(item: $editingCamera) { camera in
            CameraFormView(title: "Edit Camera", camera: camera) { updated in
                store.update(updated)
                syncSessions()
            }
        }
        .sheet(isPresented: $panels.isManagingCameras) {
            ManageCamerasView()
        }
        .sheet(isPresented: $panels.isShowingImpressum) {
            ImpressumView()
        }
        .sheet(isPresented: $panels.isShowingLogs) {
            LogView()
        }
        .overlay { expandedOverlay }
        .onAppear {
            syncSessions()
            presentPendingCameraIfNeeded()
        }
        .onChange(of: store.cameras) { syncSessions() }
        .onChange(of: store.cameraToPresent) { presentPendingCameraIfNeeded() }
    }

    // MARK: - Layout

    /// The camera grid (or empty state), preceded on tvOS by a visible,
    /// focusable action bar so the menu is reachable with the Siri Remote
    /// instead of being hidden in the navigation toolbar.
    @ViewBuilder
    private var content: some View {
        #if os(tvOS)
        VStack(spacing: 0) {
            tvActionBar
            cameraArea
        }
        #else
        cameraArea
        #endif
    }

    @ViewBuilder
    private var cameraArea: some View {
        if store.cameras.isEmpty {
            emptyState
        } else {
            cameraGrid
        }
    }

    #if os(tvOS)
    /// A row of focusable actions shown above the grid on tvOS.
    private var tvActionBar: some View {
        HStack(spacing: 16) {
            Text("RTSPly")
                .font(.largeTitle.bold())
            Spacer()
            primaryMenuItems
            Menu {
                secondaryMenuItems
            } label: {
                Label("More", systemImage: "ellipsis.circle")
            }
        }
        .padding(.horizontal, 48)
        .padding(.vertical, 28)
    }
    #endif

    // MARK: - Menu items

    /// The main camera actions, shared by the tvOS action bar and the
    /// toolbar menu on other platforms.
    @ViewBuilder
    private var primaryMenuItems: some View {
        Button("Add Camera…", systemImage: "plus") {
            panels.isAddingCamera = true
        }
        Button("Manage Cameras…", systemImage: "slider.horizontal.3") {
            panels.isManagingCameras = true
        }
    }

    /// Secondary actions (sync, language, logs, impressum) shown in a menu.
    @ViewBuilder
    private var secondaryMenuItems: some View {
        @Bindable var store = store
        Toggle(isOn: $store.isSyncEnabled) {
            Label("iCloud Sync", systemImage: "arrow.triangle.2.circlepath.icloud")
        }
        Picker(selection: $appLanguageRaw) {
            ForEach(AppLanguage.allCases) { language in
                Text(language.label).tag(language.rawValue)
            }
        } label: {
            Label("Language", systemImage: "globe")
        }
        #if !os(tvOS)
        .pickerStyle(.menu)
        #endif
        Button("Logs", systemImage: "doc.text.magnifyingglass") {
            panels.isShowingLogs = true
        }
        Button("Impressum", systemImage: "info.circle") {
            panels.isShowingImpressum = true
        }
    }

    /// Expands the camera requested from the menu bar, if any.
    private func presentPendingCameraIfNeeded() {
        guard let id = store.cameraToPresent else { return }
        store.cameraToPresent = nil
        guard let camera = store.cameras.first(where: { $0.id == id }) else { return }
        withAnimation(.easeInOut(duration: 0.2)) {
            expandedCamera = camera
        }
    }

    // MARK: - Grid

    private var cameraGrid: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 16)],
                      spacing: 16) {
                ForEach(store.cameras) { camera in
                    if let session = sessions[camera.id] {
                        Button {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                expandedCamera = camera
                            }
                        } label: {
                            CameraTileView(camera: camera, session: session)
                        }
                        .cameraTileButtonStyle()
                        .contextMenu {
                            Button("Expand", systemImage: "arrow.up.left.and.arrow.down.right") {
                                expandedCamera = camera
                            }
                            Button("Edit…", systemImage: "pencil") {
                                editingCamera = camera
                            }
                            Divider()
                            Button("Remove", systemImage: "trash", role: .destructive) {
                                store.remove(camera)
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            AppLogoView(size: 96)
            Text("No Cameras Yet")
                .font(.title2.bold())
            Text("Add your first RTSP camera to start watching.")
                .foregroundStyle(.secondary)
            Button {
                panels.isAddingCamera = true
            } label: {
                Label("Add Camera", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @ViewBuilder
    private var expandedOverlay: some View {
        if let camera = expandedCamera {
            ExpandedCameraView(camera: camera) {
                withAnimation(.easeInOut(duration: 0.2)) {
                    expandedCamera = nil
                }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }

    // MARK: - Session management

    /// Keeps one live stream session per configured camera; sessions of
    /// removed or edited cameras are shut down.
    private func syncSessions() {
        var updated: [UUID: RTSPStreamSession] = [:]
        for camera in store.cameras {
            if let existing = sessions[camera.id], existing.camera == camera {
                updated[camera.id] = existing
            } else {
                sessions[camera.id]?.stop()
                let session = RTSPStreamSession(camera: camera)
                session.start()
                updated[camera.id] = session
            }
        }
        for (id, session) in sessions where updated[id] == nil {
            session.stop()
        }
        sessions = updated

        if let expanded = expandedCamera,
           !store.cameras.contains(where: { $0.id == expanded.id }) {
            expandedCamera = nil
        }
    }
}

#Preview {
    ContentView()
        .environment(CameraStore())
        .environment(PanelState())
}
