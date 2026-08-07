//
//  CameraFormView.swift
//  RTSPly
//

import SwiftUI

/// Form for adding or editing a camera. The resulting RTSP URL is assembled
/// live from the individual fields and shown at the bottom.
struct CameraFormView: View {
    @Environment(\.dismiss) private var dismiss

    let title: LocalizedStringKey
    let onSave: (Camera) -> Void

    @State private var draft: Camera
    @State private var portText: String

    init(title: LocalizedStringKey, camera: Camera = Camera(), onSave: @escaping (Camera) -> Void) {
        self.title = title
        self.onSave = onSave
        _draft = State(initialValue: camera)
        _portText = State(initialValue: String(camera.port))
    }

    private var resultCamera: Camera {
        var camera = draft
        camera.port = Int(portText.trimmingCharacters(in: .whitespaces)) ?? 554
        return camera
    }

    private var isValid: Bool {
        guard let port = Int(portText.trimmingCharacters(in: .whitespaces)),
              (1...65535).contains(port) else { return false }
        return resultCamera.isValid
    }

    var body: some View {
        #if os(macOS)
        VStack(spacing: 0) {
            Text(title)
                .font(.title3.bold())
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()

            formContent

            Divider()

            HStack {
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save") {
                    onSave(resultCamera)
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(!isValid)
            }
            .padding()
        }
        .frame(width: 460, height: 560)
        #else
        NavigationStack {
            formContent
                .navigationTitle(title)
                #if os(iOS)
                .navigationBarTitleDisplayMode(.inline)
                #endif
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", role: .cancel) { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            onSave(resultCamera)
                            dismiss()
                        }
                        .disabled(!isValid)
                    }
                }
        }
        #endif
    }

    private var formContent: some View {
        Form {
            Section("Camera") {
                TextField("Name", text: $draft.name, prompt: Text("Front Door"))
            }
            Section("Connection") {
                TextField("Address (IP or DNS)", text: $draft.host, prompt: Text("192.168.1.10"))
                    .autocorrectionDisabled()
                    .noAutocapitalization()
                TextField("Port", text: $portText, prompt: Text("554"))
                    .numericKeyboard()
                TextField("Stream Path (optional)", text: $draft.path, prompt: Text("/stream1"))
                    .autocorrectionDisabled()
                    .noAutocapitalization()
            }
            Section("Credentials") {
                TextField("Username", text: $draft.username, prompt: Text("admin"))
                    .autocorrectionDisabled()
                    .noAutocapitalization()
                SecureField("Password", text: $draft.password)
            }
            Section {
                Toggle("Sync via iCloud", isOn: $draft.syncEnabled)
            } header: {
                Text("Sync")
            } footer: {
                Text("When off, this camera stays on this device only.")
            }
            Section("Resulting URL") {
                Group {
                    if resultCamera.isValid {
                        Text(resultCamera.maskedURLString)
                    } else {
                        Text("Enter an address to see the URL")
                    }
                }
                .font(.system(.callout, design: .monospaced))
                .foregroundStyle(.secondary)
                #if !os(tvOS)
                .textSelection(.enabled)
                #endif
            }
        }
        .formStyle(.grouped)
    }
}
