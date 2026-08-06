//
//  RTPDepacketizer.swift
//  RTSP watcher
//

import Foundation

/// Reassembles H.264 (RFC 6184) or H.265 (RFC 7798) NAL units from RTP
/// payloads and groups them into access units (one video frame each).
nonisolated final class RTPDepacketizer {
    private let codec: VideoCodec
    private let onAccessUnit: ([Data]) -> Void

    private var fragment = Data()
    private var fragmentActive = false
    private var accessUnit: [Data] = []
    private var currentTimestamp: UInt32?

    init(codec: VideoCodec, onAccessUnit: @escaping ([Data]) -> Void) {
        self.codec = codec
        self.onAccessUnit = onAccessUnit
    }

    func process(payload: Data, timestamp: UInt32, marker: Bool) {
        if let current = currentTimestamp, current != timestamp {
            flushAccessUnit()
        }
        currentTimestamp = timestamp

        switch codec {
        case .h264: processH264(payload)
        case .h265: processH265(payload)
        }

        // The RTP marker bit signals the last packet of an access unit.
        if marker { flushAccessUnit() }
    }

    private func flushAccessUnit() {
        guard !accessUnit.isEmpty else { return }
        let unit = accessUnit
        accessUnit = []
        onAccessUnit(unit)
    }

    private func processH264(_ payload: Data) {
        let bytes = [UInt8](payload)
        guard let first = bytes.first else { return }
        let nalType = first & 0x1F

        switch nalType {
        case 1...23:
            accessUnit.append(payload)
        case 24: // STAP-A: multiple NAL units, each prefixed with a 2-byte size
            var index = 1
            while index + 2 <= bytes.count {
                let size = Int(bytes[index]) << 8 | Int(bytes[index + 1])
                index += 2
                guard size > 0, index + size <= bytes.count else { break }
                accessUnit.append(Data(bytes[index..<index + size]))
                index += size
            }
        case 28: // FU-A: one NAL unit fragmented across multiple packets
            guard bytes.count >= 2 else { return }
            let fuHeader = bytes[1]
            let isStart = fuHeader & 0x80 != 0
            let isEnd = fuHeader & 0x40 != 0
            if isStart {
                // Reconstruct the original NAL header from indicator + FU header.
                fragment = Data([(first & 0xE0) | (fuHeader & 0x1F)])
                fragmentActive = true
            }
            guard fragmentActive, bytes.count > 2 else { return }
            fragment.append(contentsOf: bytes[2...])
            if isEnd {
                accessUnit.append(fragment)
                fragment = Data()
                fragmentActive = false
            }
        default:
            break
        }
    }

    private func processH265(_ payload: Data) {
        let bytes = [UInt8](payload)
        guard bytes.count >= 2 else { return }
        let nalType = (bytes[0] >> 1) & 0x3F

        switch nalType {
        case 48: // Aggregation packet
            var index = 2
            while index + 2 <= bytes.count {
                let size = Int(bytes[index]) << 8 | Int(bytes[index + 1])
                index += 2
                guard size > 0, index + size <= bytes.count else { break }
                accessUnit.append(Data(bytes[index..<index + size]))
                index += size
            }
        case 49: // Fragmentation unit
            guard bytes.count >= 3 else { return }
            let fuHeader = bytes[2]
            let isStart = fuHeader & 0x80 != 0
            let isEnd = fuHeader & 0x40 != 0
            if isStart {
                // Rebuild the 2-byte NAL header with the original type.
                let firstByte = (bytes[0] & 0x81) | ((fuHeader & 0x3F) << 1)
                fragment = Data([firstByte, bytes[1]])
                fragmentActive = true
            }
            guard fragmentActive, bytes.count > 3 else { return }
            fragment.append(contentsOf: bytes[3...])
            if isEnd {
                accessUnit.append(fragment)
                fragment = Data()
                fragmentActive = false
            }
        default:
            accessUnit.append(payload)
        }
    }
}
