//
//  SDPVideoDescription.swift
//  RTSP watcher
//

import Foundation

/// Video codecs supported by the RTSP engine.
nonisolated enum VideoCodec: Sendable {
    case h264
    case h265
}

/// The relevant parts of the first video media section of an SDP document
/// returned by an RTSP DESCRIBE request.
nonisolated struct SDPVideoDescription: Sendable {
    var payloadType: Int
    var codec: VideoCodec
    var control: String?
    /// Out-of-band parameter sets (SPS/PPS for H.264, VPS/SPS/PPS for H.265).
    var parameterSets: [Data]

    static func parse(_ sdp: String) -> SDPVideoDescription? {
        var inVideoSection = false
        var payloadType: Int?
        var codec: VideoCodec?
        var control: String?
        var vps: [Data] = []
        var sps: [Data] = []
        var pps: [Data] = []
        var legacySets: [Data] = []

        for rawLine in sdp.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)

            if line.hasPrefix("m=") {
                // Only the first video section is used.
                if inVideoSection { break }
                inVideoSection = line.hasPrefix("m=video")
                if inVideoSection {
                    // m=video 0 RTP/AVP 96
                    let parts = line.components(separatedBy: " ")
                    if parts.count >= 4 { payloadType = Int(parts[3]) }
                }
                continue
            }
            guard inVideoSection else { continue }

            if line.hasPrefix("a=rtpmap:") {
                // a=rtpmap:96 H264/90000
                let body = line.dropFirst("a=rtpmap:".count)
                let parts = body.components(separatedBy: " ")
                guard parts.count >= 2 else { continue }
                if let declared = payloadType, Int(parts[0]) != declared { continue }
                switch parts[1].components(separatedBy: "/").first?.uppercased() {
                case "H264": codec = .h264
                case "H265", "HEVC": codec = .h265
                default: continue
                }
                payloadType = Int(parts[0]) ?? payloadType
            } else if line.hasPrefix("a=control:") {
                control = String(line.dropFirst("a=control:".count))
            } else if line.hasPrefix("a=fmtp:") {
                // a=fmtp:96 packetization-mode=1;sprop-parameter-sets=Z0IA...,aM4...
                let body = String(line.dropFirst("a=fmtp:".count))
                guard let space = body.firstIndex(of: " ") else { continue }
                for parameter in body[body.index(after: space)...].components(separatedBy: ";") {
                    let pair = parameter.split(separator: "=", maxSplits: 1)
                    guard pair.count == 2 else { continue }
                    let key = pair[0].trimmingCharacters(in: .whitespaces).lowercased()
                    let value = pair[1].trimmingCharacters(in: .whitespaces)
                    switch key {
                    case "sprop-parameter-sets": legacySets = decodeBase64List(value)
                    case "sprop-vps": vps = decodeBase64List(value)
                    case "sprop-sps": sps = decodeBase64List(value)
                    case "sprop-pps": pps = decodeBase64List(value)
                    default: break
                    }
                }
            }
        }

        guard let payloadType, let codec else { return nil }
        return SDPVideoDescription(payloadType: payloadType,
                                   codec: codec,
                                   control: control,
                                   parameterSets: vps + sps + pps + legacySets)
    }

    private static func decodeBase64List(_ value: String) -> [Data] {
        value.components(separatedBy: ",").compactMap { component in
            // Some cameras omit base64 padding.
            var base64 = component.trimmingCharacters(in: .whitespaces)
            while base64.count % 4 != 0 { base64.append("=") }
            return Data(base64Encoded: base64)
        }
    }
}
