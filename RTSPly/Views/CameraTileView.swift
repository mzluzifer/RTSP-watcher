//
//  CameraTileView.swift
//  RTSPly
//

import SwiftUI

/// A thumbnail tile for the camera grid.
struct CameraTileView: View {
    let camera: Camera
    let session: RTSPStreamSession

    var body: some View {
        CameraStreamView(session: session, compact: true)
            .aspectRatio(16.0 / 9.0, contentMode: .fit)
            .overlay(alignment: .bottomLeading) { nameBar }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(.white.opacity(0.1))
            )
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private var nameBar: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)
            Text(camera.displayName)
                .font(.callout.weight(.medium))
                .foregroundStyle(.white)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [.black.opacity(0.75), .clear],
                           startPoint: .bottom, endPoint: .top)
        )
    }

    private var statusColor: Color {
        switch session.status {
        case .playing: .green
        case .idle, .connecting: .orange
        case .failed: .red
        }
    }
}

/// The full-size player shown when a tile is clicked. Uses its own stream
/// session so the thumbnail connections stay untouched.
struct ExpandedCameraView: View {
    let camera: Camera
    let onClose: () -> Void

    @State private var session: RTSPStreamSession?

    var body: some View {
        ZStack {
            Color.black.opacity(0.92)
                .ignoresSafeArea()
                .onTapGesture(perform: onClose)

            VStack(spacing: 12) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(camera.displayName)
                            .font(.title2.bold())
                            .foregroundStyle(.white)
                        Text(camera.maskedURLString)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.5))
                            #if !os(tvOS)
                            .textSelection(.enabled)
                            #endif
                    }
                    Spacer()
                    Button(action: onClose) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title)
                            .foregroundStyle(.white.opacity(0.7))
                    }
                    .buttonStyle(.plain)
                    #if !os(tvOS)
                    .keyboardShortcut(.cancelAction)
                    #endif
                    .help("Close")
                }

                if let session {
                    CameraStreamView(session: session)
                        .aspectRatio(16.0 / 9.0, contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(24)
        }
        #if os(tvOS)
        // The Siri Remote's Menu button is the natural "back" gesture.
        .onExitCommand(perform: onClose)
        #endif
        .onAppear {
            let session = RTSPStreamSession(camera: camera)
            session.start()
            self.session = session
        }
        .onDisappear {
            session?.stop()
            session = nil
        }
    }
}
