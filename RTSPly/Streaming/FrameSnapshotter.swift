//
//  FrameSnapshotter.swift
//  RTSP watcher
//

import Foundation
import CoreMedia
import CoreVideo
import VideoToolbox

/// Decodes a single compressed keyframe sample into a CGImage, used to
/// produce still snapshots for the widget extension.
nonisolated enum FrameSnapshotter {
    static func makeImage(from sample: CMSampleBuffer) -> CGImage? {
        guard let format = CMSampleBufferGetFormatDescription(sample) else { return nil }

        var sessionOut: VTDecompressionSession?
        let attributes = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        ] as CFDictionary
        guard VTDecompressionSessionCreate(allocator: kCFAllocatorDefault,
                                           formatDescription: format,
                                           decoderSpecification: nil,
                                           imageBufferAttributes: attributes,
                                           outputCallback: nil,
                                           decompressionSessionOut: &sessionOut) == noErr,
              let session = sessionOut else { return nil }
        defer { VTDecompressionSessionInvalidate(session) }

        var image: CGImage?
        // Decoding is synchronous because the async flag is not set.
        VTDecompressionSessionDecodeFrame(session,
                                          sampleBuffer: sample,
                                          flags: [],
                                          infoFlagsOut: nil) { status, _, imageBuffer, _, _ in
            guard status == noErr, let imageBuffer else { return }
            var cgImage: CGImage?
            VTCreateCGImageFromCVPixelBuffer(imageBuffer, options: nil, imageOut: &cgImage)
            image = cgImage
        }
        return image
    }
}
