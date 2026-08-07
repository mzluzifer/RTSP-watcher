//
//  ManageCamerasView.swift
//  RTSPly
//

import SwiftUI

/// Sheet for adding, editing, and removing cameras.
struct ManageCamerasView: View {
    @Environment(CameraStore.self) private var store
    @Environment(\.dismiss) private var dismiss

    @State private var editingCamera: Camera?
    @State private var isAddingCamera = false

    var body: some View {
        content
            .sheet(item: $editingCamera) { camera in
                CameraFormView(title: "Edit Camera", camera: camera) { store.update($0) }
            }
            .sheet(isPresented: $isAddingCamera) {
                CameraFormView(title: "Add Camera") { store.add($0) }
            }
    }

    @ViewBuilder
    private var content: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            HStack {
                Text("Manage Cameras")
                    .font(.title3.bold())
                Spacer()
                Button {
                    isAddingCamera = true
                } label: {
                    Label("Add", systemImage: "plus")
                }
            }
            .padding()

            Divider()

            cameraList

            Divider()

            HStack {
                Spacer()
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding()
        }
        .frame(width: 520, height: 440)
        #else
        NavigationStack {
            cameraList
                .navigationTitle("Manage Cameras")
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    #if os(iOS)
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Add", systemImage: "plus") {
                            isAddingCamera = true
                        }
                    }
                    #else
                    ToolbarItem(placement: .primaryAction) {
                        Button("Add", systemImage: "plus") {
                            isAddingCamera = true
                        }
                    }
                    #endif
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        #endif
    }

    @ViewBuilder
    private var cameraList: some View {
        if store.cameras.isEmpty {
            ContentUnavailableView("No Cameras",
                                   systemImage: "video.slash",
                                   description: Text("Use “Add” to configure your first camera."))
                .frame(maxHeight: .infinity)
        } else {
            List(store.cameras) { camera in
                cameraRow(camera)
            }
        }
    }

    /// The camera's icon, name, and masked URL — shared by every platform's
    /// row layout.
    private func rowLabel(_ camera: Camera) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "video.fill")
                .font(.title3)
                .foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(camera.displayName)
                    .fontWeight(.medium)
                Text(camera.maskedURLString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer()
            if !camera.syncEnabled {
                Image(systemName: "icloud.slash")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func cameraRow(_ camera: Camera) -> some View {
        #if os(tvOS)
        // The focus engine can only reach buttons, so the whole row edits the
        // camera and a trailing button removes it — both focusable.
        HStack(spacing: 24) {
            Button {
                editingCamera = camera
            } label: {
                rowLabel(camera)
            }
            Button(role: .destructive) {
                store.remove(camera)
            } label: {
                Image(systemName: "trash")
            }
        }
        .padding(.vertical, 8)
        #elseif os(macOS)
        HStack(spacing: 12) {
            rowLabel(camera)
            Button {
                editingCamera = camera
            } label: {
                Image(systemName: "pencil")
            }
            .buttonStyle(.borderless)
            .help("Edit camera")
            Button(role: .destructive) {
                store.remove(camera)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.borderless)
            .help("Remove camera")
        }
        .padding(.vertical, 4)
        #else
        rowLabel(camera)
            .padding(.vertical, 4)
            .swipeActions(edge: .trailing) {
                Button(role: .destructive) {
                    store.remove(camera)
                } label: {
                    Label("Delete", systemImage: "trash")
                }
                Button {
                    editingCamera = camera
                } label: {
                    Label("Edit", systemImage: "pencil")
                }
                .tint(.orange)
            }
        #endif
    }
}
