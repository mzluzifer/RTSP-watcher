//
//  RTSPClient.swift
//  RTSP watcher
//

import Foundation
import Network
import CoreMedia
import CryptoKit

nonisolated protocol RTSPClientDelegate: AnyObject {
    func rtspClient(_ client: RTSPClient, didChange state: RTSPClient.State)
    func rtspClient(_ client: RTSPClient, didProduce sampleBuffer: CMSampleBuffer, isKeyframe: Bool)
}

/// A minimal RTSP 1.0 client that plays a single video stream over
/// RTP/AVP/TCP (interleaved) and delivers decodable CMSampleBuffers.
///
/// Supports H.264 and H.265 streams with no, Basic, or Digest authentication.
/// One instance handles exactly one connection attempt; create a fresh
/// instance to reconnect.
///
/// `@unchecked Sendable`: all mutable state is confined to the private
/// serial `queue`; every closure that touches it hops onto that queue.
nonisolated final class RTSPClient: @unchecked Sendable {
    enum State: Equatable {
        case connecting
        case playing
        case failed(String)
        case stopped
    }

    weak var delegate: RTSPClientDelegate?

    private let url: URL
    private let queue = DispatchQueue(label: "rtsp.client")
    private var connection: NWConnection?
    private var buffer = Data()
    private var cseq = 0
    private var sessionID: String?
    private var authorizationHeader: ((_ method: String, _ uri: String) -> String)?
    private var didRetryAuthorization = false
    private var pendingRequest: (method: String, url: String)?
    private var contentBase: String?
    private var video: SDPVideoDescription?
    private var depacketizer: RTPDepacketizer?
    private var sampleFactory: VideoSampleFactory?
    private var keepaliveTimer: DispatchSourceTimer?
    private var timeoutTimer: DispatchSourceTimer?
    private var isStreaming = false
    private var isFinished = false

    init(url: URL) {
        self.url = url
    }

    func start() {
        queue.async { self.connect() }
    }

    func stop() {
        queue.async {
            guard !self.isFinished else { return }
            self.isFinished = true
            self.cancelTimers()
            if self.sessionID != nil {
                self.sendRequest(method: "TEARDOWN", url: self.requestURLString)
            }
            self.connection?.cancel()
            self.connection = nil
            self.notify(.stopped)
        }
    }

    // MARK: - Connection

    /// The request URL without embedded credentials (auth goes into headers).
    private var requestURLString: String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url.absoluteString
        }
        components.user = nil
        components.password = nil
        return components.string ?? url.absoluteString
    }

    private func connect() {
        guard let host = url.host, !host.isEmpty,
              let portValue = UInt16(exactly: url.port ?? 554),
              let port = NWEndpoint.Port(rawValue: portValue) else {
            fail("Invalid camera address")
            return
        }

        notify(.connecting)
        AppLog.shared.info("[\(host)] Opening TCP connection to \(host):\(portValue)")
        let connection = NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp)
        self.connection = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.sendRequest(method: "OPTIONS", url: self.requestURLString)
            case .failed(let error):
                self.fail(error.localizedDescription)
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive()

        // Give the whole handshake a hard deadline.
        let timeout = DispatchSource.makeTimerSource(queue: queue)
        timeout.schedule(deadline: .now() + 15)
        timeout.setEventHandler { [weak self] in
            guard let self, !self.isStreaming else { return }
            self.fail("Connection timed out")
        }
        timeout.resume()
        timeoutTimer = timeout
    }

    private func receive() {
        connection?.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.isFinished else { return }
            if let data, !data.isEmpty {
                self.buffer.append(data)
                self.processBuffer()
            }
            if let error {
                self.fail(error.localizedDescription)
                return
            }
            if isComplete {
                self.fail("Connection closed by camera")
                return
            }
            self.receive()
        }
    }

    // MARK: - Requests

    private func sendRequest(method: String, url urlString: String, extraHeaders: [String: String] = [:]) {
        cseq += 1
        var lines = [
            "\(method) \(urlString) RTSP/1.0",
            "CSeq: \(cseq)",
            "User-Agent: RTSP Watcher/1.0",
        ]
        if let sessionID {
            lines.append("Session: \(sessionID)")
        }
        if let authorizationHeader {
            lines.append("Authorization: \(authorizationHeader(method, urlString))")
        }
        for (key, value) in extraHeaders {
            lines.append("\(key): \(value)")
        }
        let message = lines.joined(separator: "\r\n") + "\r\n\r\n"
        pendingRequest = (method, urlString)
        connection?.send(content: Data(message.utf8), completion: .contentProcessed { _ in })
    }

    // MARK: - Incoming data

    private func processBuffer() {
        while !buffer.isEmpty {
            if buffer[buffer.startIndex] == 0x24 { // '$' interleaved binary frame
                guard buffer.count >= 4 else { return }
                let channel = buffer[buffer.index(buffer.startIndex, offsetBy: 1)]
                let high = Int(buffer[buffer.index(buffer.startIndex, offsetBy: 2)])
                let low = Int(buffer[buffer.index(buffer.startIndex, offsetBy: 3)])
                let length = high << 8 | low
                guard buffer.count >= 4 + length else { return }
                let payloadStart = buffer.index(buffer.startIndex, offsetBy: 4)
                let payloadEnd = buffer.index(payloadStart, offsetBy: length)
                let payload = Data(buffer[payloadStart..<payloadEnd])
                buffer.removeSubrange(buffer.startIndex..<payloadEnd)
                if channel == 0 { // channel 0 = RTP video, channel 1 = RTCP (ignored)
                    handleRTPPacket(payload)
                }
            } else {
                guard let headerRange = buffer.range(of: Data("\r\n\r\n".utf8)) else { return }
                let headerData = buffer[buffer.startIndex..<headerRange.lowerBound]
                guard let headerText = String(data: headerData, encoding: .utf8) else {
                    fail("Unreadable response from camera")
                    return
                }
                let (status, headers) = Self.parseResponse(headerText)
                let contentLength = Int(headers["content-length"] ?? "0") ?? 0
                let bodyStart = headerRange.upperBound
                guard buffer.distance(from: bodyStart, to: buffer.endIndex) >= contentLength else { return }
                let bodyEnd = buffer.index(bodyStart, offsetBy: contentLength)
                let body = Data(buffer[bodyStart..<bodyEnd])
                buffer.removeSubrange(buffer.startIndex..<bodyEnd)
                if status > 0 {
                    handleResponse(status: status, headers: headers, body: body)
                }
            }
        }
    }

    private static func parseResponse(_ text: String) -> (status: Int, headers: [String: String]) {
        let lines = text.components(separatedBy: "\r\n")
        var status = 0
        if let first = lines.first, first.hasPrefix("RTSP/") {
            let parts = first.components(separatedBy: " ")
            if parts.count >= 2 { status = Int(parts[1]) ?? 0 }
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if key == "www-authenticate", let existing = headers[key] {
                // Servers may offer several schemes on separate lines.
                headers[key] = existing + "\n" + value
            } else {
                headers[key] = value
            }
        }
        return (status, headers)
    }

    // MARK: - RTSP state machine

    private func handleResponse(status: Int, headers: [String: String], body: Data) {
        guard let request = pendingRequest else { return }

        // Handshake progression; keepalive replies while streaming are not logged.
        if !isStreaming {
            AppLog.shared.info("[\(url.host ?? "?")] \(request.method) → \(status)")
        }

        if status == 401, !didRetryAuthorization, let challenge = headers["www-authenticate"] {
            didRetryAuthorization = true
            configureAuthorization(from: challenge)
            if authorizationHeader != nil {
                sendRequest(method: request.method, url: request.url)
                return
            }
        }

        guard (200..<300).contains(status) else {
            if status == 401 {
                fail("Authentication failed – check username and password")
            } else {
                fail("Camera returned error \(status) for \(request.method)")
            }
            return
        }

        switch request.method {
        case "OPTIONS":
            guard !isStreaming else { return } // keepalive reply
            sendRequest(method: "DESCRIBE", url: requestURLString,
                        extraHeaders: ["Accept": "application/sdp"])
        case "DESCRIBE":
            handleDescribe(headers: headers, body: body)
        case "SETUP":
            guard let session = headers["session"] else {
                fail("Camera did not return a session")
                return
            }
            sessionID = session.components(separatedBy: ";").first?
                .trimmingCharacters(in: .whitespaces)
            sendRequest(method: "PLAY", url: resolveControl(nil),
                        extraHeaders: ["Range": "npt=0.000-"])
        case "PLAY":
            isStreaming = true
            timeoutTimer?.cancel()
            timeoutTimer = nil
            startKeepalive()
            notify(.playing)
        default:
            break
        }
    }

    private func handleDescribe(headers: [String: String], body: Data) {
        contentBase = headers["content-base"] ?? headers["content-location"]
        guard let sdp = String(data: body, encoding: .utf8),
              let video = SDPVideoDescription.parse(sdp) else {
            fail("No supported video stream found (H.264/H.265)")
            return
        }
        self.video = video
        sampleFactory = VideoSampleFactory(codec: video.codec, parameterSets: video.parameterSets)
        depacketizer = RTPDepacketizer(codec: video.codec) { [weak self] accessUnit in
            self?.handleAccessUnit(accessUnit)
        }
        sendRequest(method: "SETUP", url: resolveControl(video.control),
                    extraHeaders: ["Transport": "RTP/AVP/TCP;unicast;interleaved=0-1"])
    }

    private func resolveControl(_ control: String?) -> String {
        let base = contentBase ?? requestURLString
        guard let control, !control.isEmpty, control != "*" else { return base }
        if control.lowercased().hasPrefix("rtsp://") { return control }
        return base.hasSuffix("/") ? base + control : base + "/" + control
    }

    // MARK: - Authentication

    private func configureAuthorization(from challenge: String) {
        let user = url.user(percentEncoded: false) ?? ""
        let password = url.password(percentEncoded: false) ?? ""
        let schemes = challenge.components(separatedBy: "\n")

        if let digest = schemes.first(where: { $0.hasPrefix("Digest") }) {
            let parameters = Self.parseAuthParameters(String(digest.dropFirst("Digest".count)))
            guard let realm = parameters["realm"], let nonce = parameters["nonce"] else { return }
            authorizationHeader = { method, uri in
                // MD5 is mandated by the RTSP digest scheme; it is not used
                // here as a general-purpose security primitive.
                let ha1 = Self.md5Hex("\(user):\(realm):\(password)")
                let ha2 = Self.md5Hex("\(method):\(uri)")
                let response = Self.md5Hex("\(ha1):\(nonce):\(ha2)")
                return "Digest username=\"\(user)\", realm=\"\(realm)\", nonce=\"\(nonce)\", uri=\"\(uri)\", response=\"\(response)\""
            }
        } else if schemes.contains(where: { $0.hasPrefix("Basic") }) {
            let token = Data("\(user):\(password)".utf8).base64EncodedString()
            authorizationHeader = { _, _ in "Basic \(token)" }
        }
    }

    private static func parseAuthParameters(_ text: String) -> [String: String] {
        var parameters: [String: String] = [:]
        for part in text.components(separatedBy: ",") {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2 else { continue }
            let key = pair[0].trimmingCharacters(in: .whitespaces).lowercased()
            let value = pair[1].trimmingCharacters(in: CharacterSet(charactersIn: " \""))
            parameters[key] = value
        }
        return parameters
    }

    private static func md5Hex(_ input: String) -> String {
        Insecure.MD5.hash(data: Data(input.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    // MARK: - RTP

    private func handleRTPPacket(_ packet: Data) {
        let bytes = [UInt8](packet)
        guard bytes.count > 12, bytes[0] >> 6 == 2 else { return }

        let csrcCount = Int(bytes[0] & 0x0F)
        let hasExtension = bytes[0] & 0x10 != 0
        let hasPadding = bytes[0] & 0x20 != 0
        let marker = bytes[1] & 0x80 != 0
        let payloadType = Int(bytes[1] & 0x7F)
        guard let video, payloadType == video.payloadType else { return }

        let timestamp = UInt32(bytes[4]) << 24 | UInt32(bytes[5]) << 16
            | UInt32(bytes[6]) << 8 | UInt32(bytes[7])

        var offset = 12 + csrcCount * 4
        if hasExtension {
            guard bytes.count >= offset + 4 else { return }
            let extensionLength = Int(bytes[offset + 2]) << 8 | Int(bytes[offset + 3])
            offset += 4 + extensionLength * 4
        }
        var end = bytes.count
        if hasPadding, let paddingLength = bytes.last {
            end -= Int(paddingLength)
        }
        guard offset < end, end <= bytes.count else { return }

        depacketizer?.process(payload: Data(bytes[offset..<end]), timestamp: timestamp, marker: marker)
    }

    private func handleAccessUnit(_ nalUnits: [Data]) {
        guard let result = sampleFactory?.makeSampleBuffer(from: nalUnits) else { return }
        delegate?.rtspClient(self, didProduce: result.sample, isKeyframe: result.isKeyframe)
    }

    // MARK: - Housekeeping

    private func startKeepalive() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 25, repeating: 25)
        timer.setEventHandler { [weak self] in
            guard let self, self.isStreaming, !self.isFinished else { return }
            self.sendRequest(method: "OPTIONS", url: self.requestURLString)
        }
        timer.resume()
        keepaliveTimer = timer
    }

    private func cancelTimers() {
        keepaliveTimer?.cancel()
        keepaliveTimer = nil
        timeoutTimer?.cancel()
        timeoutTimer = nil
    }

    private func fail(_ message: String) {
        guard !isFinished else { return }
        isFinished = true
        isStreaming = false
        cancelTimers()
        connection?.cancel()
        connection = nil
        notify(.failed(message))
    }

    private func notify(_ state: State) {
        delegate?.rtspClient(self, didChange: state)
    }
}
