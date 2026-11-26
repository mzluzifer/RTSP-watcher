//
//  RTSPStreamSession.swift
//  RTSPly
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
    @ObservationIgnored private nonisolated let output: VideoOutput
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
        output = VideoOutput(renderer: layer.sampleBufferRenderer)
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
        output.flush()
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
        // Snapshot first: enqueueing hands the buffer over to the renderer.
        if isKeyframe {
            captureSnapshotIfDue(sampleBuffer)
        }
        output.enqueue(sampleBuffer)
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

/// Feeds decoded frames into a display layer's renderer.
///
/// On iOS/tvOS/macOS 27 and later, frames go through a receiver obtained from
/// a render synchronizer, which replaces the renderer's deprecated enqueue
/// and flush methods. Older macOS versions use the renderer directly.
/// Frames are enqueued from the RTSP client's network queue and flushed from
/// the main actor, matching the renderer's documented thread safety.
private nonisolated final class VideoOutput: @unchecked Sendable {
    private let renderer: AVSampleBufferVideoRenderer
    private let synchronizer = AVSampleBufferRenderSynchronizer()
    // Typed as `Any` because the receiver type doesn't exist before macOS 27.
    private let receiver: Any?

    init(renderer: AVSampleBufferVideoRenderer) {
        self.renderer = renderer
        if #available(iOS 27, tvOS 27, macOS 27, *) {
            receiver = synchronizer.sampleBufferReceiver(adding: renderer)
            // Frames are stamped with host time and marked to display
            // immediately, so run the synchronizer's clock in real time.
            synchronizer.setRate(1, time: CMClockGetTime(CMClockGetHostTimeClock()))
        } else {
            receiver = nil
        }
    }

    func flush() {
        if #available(iOS 27, tvOS 27, macOS 27, *) {
            (receiver as? AVSampleBufferVideoRenderer.Receiver)?.flush()
        } else {
            renderer.flush()
        }
    }

    func enqueue(_ sampleBuffer: CMSampleBuffer) {
        if #available(iOS 27, tvOS 27, macOS 27, *) {
            guard let receiver = receiver as? AVSampleBufferVideoRenderer.Receiver else { return }
            let result = receiver.enqueueImmediately(CMReadySampleBuffer(unsafeBuffer: sampleBuffer))
            if case .cancelledDueToFlushRequiredToResume = result {
                // Drop this frame; decoding resumes with the next keyframe.
                receiver.flush()
            }
        } else {
            if renderer.requiresFlushToResumeDecoding {
                renderer.flush()
            }
            renderer.enqueue(sampleBuffer)
        }
    }
}
