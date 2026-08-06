//
//  StreamViews.swift
//  RTSP watcher
//

import SwiftUI
import AVFoundation

#if os(macOS)

/// Hosts the AVSampleBufferDisplayLayer of a stream session inside SwiftUI.
struct StreamLayerView: NSViewRepresentable {
    let session: RTSPStreamSession

    func makeNSView(context: Context) -> LayerHostingView {
        let view = LayerHostingView()
        view.hostedLayer = session.displayLayer
        return view
    }

    func updateNSView(_ nsView: LayerHostingView, context: Context) {
        nsView.hostedLayer = session.displayLayer
    }

    final class LayerHostingView: NSView {
        var hostedLayer: CALayer? {
            didSet {
                guard oldValue !== hostedLayer else { return }
                oldValue?.removeFromSuperlayer()
                if let hostedLayer {
                    wantsLayer = true
                    layer?.addSublayer(hostedLayer)
                    needsLayout = true
                }
            }
        }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hostedLayer?.frame = bounds
            CATransaction.commit()
        }
    }
}

#else

/// Hosts the AVSampleBufferDisplayLayer of a stream session inside SwiftUI.
struct StreamLayerView: UIViewRepresentable {
    let session: RTSPStreamSession

    func makeUIView(context: Context) -> LayerHostingView {
        let view = LayerHostingView()
        view.hostedLayer = session.displayLayer
        return view
    }

    func updateUIView(_ uiView: LayerHostingView, context: Context) {
        uiView.hostedLayer = session.displayLayer
    }

    final class LayerHostingView: UIView {
        var hostedLayer: CALayer? {
            didSet {
                guard oldValue !== hostedLayer else { return }
                oldValue?.removeFromSuperlayer()
                if let hostedLayer {
                    layer.addSublayer(hostedLayer)
                    setNeedsLayout()
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            hostedLayer?.frame = bounds
            CATransaction.commit()
        }
    }
}

#endif

/// A stream with its status (spinner / error) rendered on top.
struct CameraStreamView: View {
    let session: RTSPStreamSession
    var compact = false

    var body: some View {
        ZStack {
            Color.black
            StreamLayerView(session: session)
            statusOverlay
        }
    }

    @ViewBuilder
    private var statusOverlay: some View {
        switch session.status {
        case .idle, .connecting:
            VStack(spacing: 8) {
                ProgressView()
                    .controlSize(compact ? .small : .regular)
                    .tint(.white)
                if !compact {
                    Text("Connecting…")
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
        case .failed(let message):
            ZStack {
                Color.red.opacity(0.2)
                VStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(compact ? .title3 : .largeTitle)
                        .foregroundStyle(.yellow)
                    Text("Connection Failed")
                        .font(compact ? .caption.bold() : .headline)
                        .foregroundStyle(.white)
                    // The client's error messages double as catalog keys, so
                    // they localize; unknown messages fall back to English.
                    Text(LocalizedStringKey(message))
                        .font(compact ? .caption2 : .caption)
                        .foregroundStyle(.white.opacity(0.85))
                        .multilineTextAlignment(.center)
                        .lineLimit(compact ? 2 : nil)
                        .padding(.horizontal)
                    Text("Retrying…")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.6))
                }
            }
        case .playing:
            EmptyView()
        }
    }
}
