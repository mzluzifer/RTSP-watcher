//
//  RTSPStreamSession.swift
//  RTSP watcher
//

import Foundation
import QuartzCore
import AVFoundation
import Observation

/// Owns the live stream of one camera: manages the RTSP client, feeds decoded
/// frames into a display layer, and reconnects automatically on failure.
@Observable
final class RTSPStreamSession {
    enum Status: Equatable {
        case idle
        case connecting
        case playing
        case failed(String)
    }

    let camera: Camera
    private(set) var status: Status = .idle

    @ObservationIgnored let displayLayer: AVSampleBufferDisplayLayer
    // Safe to touch off the main actor: the renderer is documented as
    // supporting enqueueing from background threads.
    @ObservationIgnored private nonisolated(unsafe) let renderer: AVSampleBufferVideoRenderer
    @ObservationIgnored private var client: RTSPClient?
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored private var isActive = false
    // Only touched from the client's serial network queue.
    @ObservationIgnored private nonisolated(unsafe) var lastSnapshotTime = Date.distantPast

    init(camera: Camera) {
        self.camera = camera
        let layer = AVSampleBufferDisplayLayer()
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
        displayLayer = layer
        renderer = layer.sampleBufferRenderer
    }

    func start() {
        guard !isActive else { return }
        isActive = true
        connect()
    }

    func stop() {
        isActive = false
        retryTask?.cancel()
        retryTask = nil
        client?.stop()
        client = nil
        status = .idle
    }

    private func connect() {
        guard isActive else { return }
        guard let url = camera.streamURL else {
            status = .failed("Invalid camera address")
            AppLog.shared.error("[\(camera.displayName)] Invalid camera address")
            return
        }
        status = .connecting
        AppLog.shared.info("[\(camera.displayName)] Connecting…")
        renderer.flush()
        let client = RTSPClient(url: url)
        client.delegate = self
        self.client = client
        client.start()
    }

    private func scheduleRetry() {
        guard isActive, retryTask == nil else { return }
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard let self, !Task.isCancelled else { return }
            self.retryTask = nil
            self.connect()
        }
    }
}

extension RTSPStreamSession: RTSPClientDelegate {
    nonisolated func rtspClient(_ client: RTSPClient, didChange state: RTSPClient.State) {
        Task { @MainActor in
            guard client === self.client else { return }
            switch state {
            case .connecting:
                self.status = .connecting
            case .playing:
                self.status = .playing
                AppLog.shared.info("[\(self.camera.displayName)] Stream playing")
            case .failed(let message):
                self.status = .failed(message)
                AppLog.shared.error("[\(self.camera.displayName)] \(message) – retrying in 5 s")
                self.scheduleRetry()
            case .stopped:
                break
            }
        }
    }

    nonisolated func rtspClient(_ client: RTSPClient, didProduce sampleBuffer: CMSampleBuffer, isKeyframe: Bool) {
        // The renderer is documented as safe to feed from a background thread.
        if renderer.requiresFlushToResumeDecoding {
            renderer.flush()
        }
        renderer.enqueue(sampleBuffer)
        if isKeyframe {
            captureSnapshotIfDue(sampleBuffer)
        }
    }

    /// Every 30 seconds, decodes the current keyframe into a JPEG in the
    /// App Group container so widgets can show a recent still image.
    private nonisolated func captureSnapshotIfDue(_ sample: CMSampleBuffer) {
        let now = Date()
        guard now.timeIntervalSince(lastSnapshotTime) >= 30 else { return }
        lastSnapshotTime = now
        guard let image = FrameSnapshotter.makeImage(from: sample) else { return }
        WidgetSnapshotWriter.shared.writeSnapshot(image, for: camera.id)
    }
}
