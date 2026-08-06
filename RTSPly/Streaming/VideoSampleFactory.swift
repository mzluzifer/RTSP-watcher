//
//  VideoSampleFactory.swift
//  RTSP watcher
//

import Foundation
import CoreMedia

/// Builds decodable CMSampleBuffers (AVCC/HVCC layout) from access units of
/// raw NAL units, tracking parameter sets (SPS/PPS/VPS) along the way.
nonisolated final class VideoSampleFactory {
    private let codec: VideoCodec
    private var vps: Data?
    private var sps: Data?
    private var pps: Data?
    private var formatDescription: CMVideoFormatDescription?
    private var formatIsStale = true

    init(codec: VideoCodec, parameterSets: [Data]) {
        self.codec = codec
        for parameterSet in parameterSets {
            _ = ingestIfParameterSet(parameterSet)
        }
    }

    func makeSampleBuffer(from accessUnit: [Data]) -> (sample: CMSampleBuffer, isKeyframe: Bool)? {
        var vclUnits: [Data] = []
        var isKeyframe = false
        for nal in accessUnit {
            guard !nal.isEmpty else { continue }
            if ingestIfParameterSet(nal) { continue }
            if isVCL(nal) {
                vclUnits.append(nal)
                if isKeyframeNAL(nal) { isKeyframe = true }
            }
        }
        guard !vclUnits.isEmpty else { return nil }

        if formatIsStale { rebuildFormatDescription() }
        guard let format = formatDescription else { return nil }

        // AVCC/HVCC layout: every NAL unit prefixed with its 4-byte length.
        var data = Data(capacity: vclUnits.reduce(0) { $0 + $1.count + 4 })
        for nal in vclUnits {
            var length = UInt32(nal.count).bigEndian
            withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
            data.append(nal)
        }
        guard let sample = makeSample(from: data, format: format, isKeyframe: isKeyframe) else {
            return nil
        }
        return (sample, isKeyframe)
    }

    private func nalType(_ nal: Data) -> UInt8 {
        let first = nal[nal.startIndex]
        switch codec {
        case .h264: return first & 0x1F
        case .h265: return (first >> 1) & 0x3F
        }
    }

    private func isVCL(_ nal: Data) -> Bool {
        switch codec {
        case .h264: return (1...5).contains(nalType(nal))
        case .h265: return nalType(nal) < 32
        }
    }

    /// Whether the NAL unit starts a decodable-from-scratch frame
    /// (IDR for H.264; BLA/IDR/CRA for H.265).
    private func isKeyframeNAL(_ nal: Data) -> Bool {
        switch codec {
        case .h264: return nalType(nal) == 5
        case .h265: return (16...21).contains(nalType(nal))
        }
    }

    private func ingestIfParameterSet(_ nal: Data) -> Bool {
        guard !nal.isEmpty else { return false }
        switch (codec, nalType(nal)) {
        case (.h264, 7): update(&sps, with: nal)
        case (.h264, 8): update(&pps, with: nal)
        case (.h265, 32): update(&vps, with: nal)
        case (.h265, 33): update(&sps, with: nal)
        case (.h265, 34): update(&pps, with: nal)
        default: return false
        }
        return true
    }

    private func update(_ slot: inout Data?, with nal: Data) {
        guard slot != nal else { return }
        slot = nal
        formatIsStale = true
    }

    private func rebuildFormatDescription() {
        formatDescription = nil
        formatIsStale = false

        switch codec {
        case .h264:
            guard let sps, let pps else { return }
            let spsBytes = [UInt8](sps)
            let ppsBytes = [UInt8](pps)
            var format: CMVideoFormatDescription?
            spsBytes.withUnsafeBufferPointer { spsBuffer in
                ppsBytes.withUnsafeBufferPointer { ppsBuffer in
                    guard let spsBase = spsBuffer.baseAddress,
                          let ppsBase = ppsBuffer.baseAddress else { return }
                    let pointers = [spsBase, ppsBase]
                    let sizes = [spsBytes.count, ppsBytes.count]
                    CMVideoFormatDescriptionCreateFromH264ParameterSets(
                        allocator: kCFAllocatorDefault,
                        parameterSetCount: 2,
                        parameterSetPointers: pointers,
                        parameterSetSizes: sizes,
                        nalUnitHeaderLength: 4,
                        formatDescriptionOut: &format)
                }
            }
            formatDescription = format
        case .h265:
            guard let vps, let sps, let pps else { return }
            let vpsBytes = [UInt8](vps)
            let spsBytes = [UInt8](sps)
            let ppsBytes = [UInt8](pps)
            var format: CMVideoFormatDescription?
            vpsBytes.withUnsafeBufferPointer { vpsBuffer in
                spsBytes.withUnsafeBufferPointer { spsBuffer in
                    ppsBytes.withUnsafeBufferPointer { ppsBuffer in
                        guard let vpsBase = vpsBuffer.baseAddress,
                              let spsBase = spsBuffer.baseAddress,
                              let ppsBase = ppsBuffer.baseAddress else { return }
                        let pointers = [vpsBase, spsBase, ppsBase]
                        let sizes = [vpsBytes.count, spsBytes.count, ppsBytes.count]
                        CMVideoFormatDescriptionCreateFromHEVCParameterSets(
                            allocator: kCFAllocatorDefault,
                            parameterSetCount: 3,
                            parameterSetPointers: pointers,
                            parameterSetSizes: sizes,
                            nalUnitHeaderLength: 4,
                            extensions: nil,
                            formatDescriptionOut: &format)
                    }
                }
            }
            formatDescription = format
        }
    }

    private func makeSample(from data: Data, format: CMVideoFormatDescription, isKeyframe: Bool) -> CMSampleBuffer? {
        var blockBuffer: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: data.count,
            blockAllocator: nil,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: data.count,
            flags: 0,
            blockBufferOut: &blockBuffer) == kCMBlockBufferNoErr,
            let block = blockBuffer else { return nil }

        let copyStatus = data.withUnsafeBytes { pointer -> OSStatus in
            guard let base = pointer.baseAddress else { return -1 }
            return CMBlockBufferReplaceDataBytes(with: base,
                                                 blockBuffer: block,
                                                 offsetIntoDestination: 0,
                                                 dataLength: data.count)
        }
        guard copyStatus == kCMBlockBufferNoErr else { return nil }

        var timing = CMSampleTimingInfo(duration: .invalid,
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var sampleSize = data.count
        var sampleBuffer: CMSampleBuffer?
        guard CMSampleBufferCreateReady(
            allocator: kCFAllocatorDefault,
            dataBuffer: block,
            formatDescription: format,
            sampleCount: 1,
            sampleTimingEntryCount: 1,
            sampleTimingArray: &timing,
            sampleSizeEntryCount: 1,
            sampleSizeArray: &sampleSize,
            sampleBufferOut: &sampleBuffer) == noErr,
            let sample = sampleBuffer else { return nil }

        // Live streams carry no wall-clock timing, so ask the renderer to
        // display every frame as soon as it is decoded.
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true),
           CFArrayGetCount(attachments) > 0 {
            let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0),
                                           to: CFMutableDictionary.self)
            CFDictionarySetValue(dictionary,
                                 Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                 Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            if !isKeyframe {
                CFDictionarySetValue(dictionary,
                                     Unmanaged.passUnretained(kCMSampleAttachmentKey_NotSync).toOpaque(),
                                     Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
            }
        }
        return sample
    }
}
