import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import Network
import PadKeyDaemonCore

private struct HTTPRequest {
    let method: String
    let path: String
    let headers: [String: String]
    let body: Data
}

private struct APIErrorEnvelope: Codable {
    struct Body: Codable {
        let code: String
        let message: String
        let traceId: String
    }

    let error: Body
}

private final class PadKeyDaemon {
    private let startedAt = Date()
    private let port: UInt16
    private let queue = DispatchQueue(label: "com.stellarlyyd.padkeyd.listener", qos: .userInitiated)
    private var listener: NWListener?
    private var listenerReady = false
    private var lastFailure: String?

    init(port: UInt16) {
        self.port = port
    }

    func run() throws -> Never {
        try start()
        print("padkeyd listening on 127.0.0.1:\(port)")
        RunLoop.main.run()
        fatalError("RunLoop exited unexpectedly")
    }

    private func start() throws {
        guard listener == nil else { return }
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NSError(domain: "padkeyd", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid port \(port)"])
        }
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: nwPort)
        let listener = try NWListener(using: parameters)
        listener.stateUpdateHandler = { [weak self] state in
            switch state {
            case .ready:
                self?.listenerReady = true
                self?.lastFailure = nil
            case .failed(let error):
                self?.listenerReady = false
                self?.lastFailure = error.localizedDescription
            case .cancelled:
                self?.listenerReady = false
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 131_072) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var nextBuffer = buffer
            if let data { nextBuffer.append(data) }
            if nextBuffer.count > 131_072 {
                self.sendError(connection, status: 413, code: "BODY_TOO_LARGE", message: "Request body is too large.")
                return
            }
            if let request = Self.parseRequest(nextBuffer) {
                self.route(request, connection: connection)
                return
            }
            if error != nil || isComplete {
                self.sendError(connection, status: 400, code: "MALFORMED_REQUEST", message: "Malformed local daemon request.")
                return
            }
            self.receive(connection, buffer: nextBuffer)
        }
    }

    private static func parseRequest(_ data: Data) -> HTTPRequest? {
        guard let headerRange = data.range(of: Data("\r\n\r\n".utf8)),
              let headerText = String(data: data[..<headerRange.lowerBound], encoding: .utf8)
        else {
            return nil
        }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let pieces = requestLine.split(separator: " ")
        guard pieces.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let separator = line.firstIndex(of: ":") else { continue }
            let key = line[..<separator].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = line[line.index(after: separator)...].trimmingCharacters(in: .whitespacesAndNewlines)
            headers[key] = value
        }
        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        let bodyStart = headerRange.upperBound
        guard data.count >= bodyStart + contentLength else { return nil }
        return HTTPRequest(
            method: String(pieces[0]).uppercased(),
            path: String(pieces[1]).components(separatedBy: "?").first ?? String(pieces[1]),
            headers: headers,
            body: data.subdata(in: bodyStart..<(bodyStart + contentLength))
        )
    }

    private func route(_ request: HTTPRequest, connection: NWConnection) {
        guard originAllowed(request.headers["origin"]) else {
            sendError(connection, status: 403, code: "ORIGIN_BLOCKED", message: "Only localhost clients can talk to padkeyd.")
            return
        }

        switch (request.method, request.path) {
        case ("GET", "/health"), ("GET", "/status"):
            sendJSON(connection, status: 200, value: status(), origin: request.headers["origin"])

        case ("GET", "/observe"):
            let observation = observe()
            appendEvent(["type": "observe", "app": observation.frontmostAppName, "tier": observation.supportTier.rawValue])
            sendJSON(connection, status: 200, value: observation, origin: request.headers["origin"])

        case ("POST", "/plan"):
            do {
                var planRequest = try JSONDecoder().decode(ComputerUsePlanRequest.self, from: request.body)
                if planRequest.observation == nil {
                    planRequest.observation = observe()
                }
                let plan = try DeterministicPlanningGateway.plan(planRequest)
                appendEvent(["type": "plan", "risk": plan.risk.rawValue, "planType": plan.type.rawValue])
                sendJSON(connection, status: 200, value: plan, origin: request.headers["origin"])
            } catch {
                sendError(connection, status: 422, code: "PLAN_FAILED", message: error.localizedDescription, origin: request.headers["origin"])
            }

        case ("GET", "/support-matrix"):
            sendJSON(connection, status: 200, value: AppSupportMatrix.tierA, origin: request.headers["origin"])

        case ("GET", "/eval/manifest"):
            sendJSON(connection, status: 200, value: CompetitiveEvalSuite.manifest, origin: request.headers["origin"])

        case ("GET", "/diagnose"):
            let report = DaemonDiagnosticReport(
                status: status(),
                supportProfiles: AppSupportMatrix.tierA,
                evalManifest: CompetitiveEvalSuite.manifest
            )
            sendJSON(connection, status: 200, value: report, origin: request.headers["origin"])

        default:
            sendError(connection, status: 404, code: "NOT_FOUND", message: "Unknown padkeyd endpoint.", origin: request.headers["origin"])
        }
    }

    private func status() -> PadKeyDaemonStatus {
        let permissions = DaemonPermissionStatus(
            accessibilityGranted: AXIsProcessTrusted(),
            screenRecordingGranted: CGPreflightScreenCaptureAccess(),
            microphoneGranted: nil
        )
        var gaps: [String] = []
        if !permissions.accessibilityGranted { gaps.append("Accessibility permission is not granted to padkeyd.") }
        if !permissions.screenRecordingGranted { gaps.append("Screen Recording permission is not granted to padkeyd.") }
        if let lastFailure { gaps.append("Listener issue: \(lastFailure)") }
        let eventLogReady = prepareEventLogDirectory() != nil
        if !eventLogReady { gaps.append("Event log directory is not writable.") }

        return PadKeyDaemonStatus(
            ok: listenerReady && gaps.filter { $0.contains("Listener") }.isEmpty,
            service: DaemonDefaults.serviceName,
            version: DaemonDefaults.version,
            state: gaps.isEmpty ? .ready : .degraded,
            startedAt: startedAt,
            uptimeSeconds: Date().timeIntervalSince(startedAt),
            pid: ProcessInfo.processInfo.processIdentifier,
            port: port,
            permissions: permissions,
            loop: ObservePlanActLoopStatus(
                observationReady: true,
                plannerReady: true,
                executorReady: false,
                verifierReady: false,
                eventLogReady: eventLogReady
            ),
            gaps: gaps
        )
    }

    private func observe() -> ObservationSnapshot {
        let app = NSWorkspace.shared.frontmostApplication
        let name = app?.localizedName ?? "Unknown app"
        let bundleIdentifier = app?.bundleIdentifier
        let pid = app?.processIdentifier
        let tier = AppSupportMatrix.tier(for: bundleIdentifier, appName: name)
        let ax = pid.map { accessibilitySummary(pid: $0) }
        return ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: name,
            bundleIdentifier: bundleIdentifier,
            processIdentifier: pid,
            supportTier: tier,
            accessibilityElementCount: ax?.count,
            focusedElementDescription: ax?.focusedDescription,
            screenRecordingGranted: CGPreflightScreenCaptureAccess(),
            ocrSummary: CGPreflightScreenCaptureAccess() ? "Screen capture is permitted; OCR worker is available to PadKey.app." : nil
        )
    }

    private func accessibilitySummary(pid: pid_t) -> (count: Int, focusedDescription: String?) {
        guard AXIsProcessTrusted() else { return (0, nil) }
        let appElement = AXUIElementCreateApplication(pid)
        var focused: AnyObject?
        let focusedDescription: String?
        if AXUIElementCopyAttributeValue(appElement, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
           let focusedElement = focused {
            focusedDescription = describe(element: focusedElement as! AXUIElement)
        } else {
            focusedDescription = nil
        }
        return (countElements(appElement, depth: 0, limit: 700), focusedDescription)
    }

    private func countElements(_ element: AXUIElement, depth: Int, limit: Int) -> Int {
        guard depth < 7, limit > 0 else { return 0 }
        var total = 1
        var children: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
              let childArray = children as? [AXUIElement]
        else {
            return total
        }
        for child in childArray {
            guard total < limit else { break }
            total += countElements(child, depth: depth + 1, limit: limit - total)
        }
        return total
    }

    private func describe(element: AXUIElement) -> String? {
        let attributes = [
            kAXTitleAttribute,
            kAXDescriptionAttribute,
            kAXRoleAttribute,
            kAXValueAttribute
        ].map { $0 as String }
        for attribute in attributes {
            var value: AnyObject?
            if AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
               let text = value as? String,
               !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
        }
        return nil
    }

    private func prepareEventLogDirectory() -> URL? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let directory = support.appendingPathComponent("PadKey/Daemon", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            return directory
        } catch {
            return nil
        }
    }

    private func appendEvent(_ fields: [String: String]) {
        guard let directory = prepareEventLogDirectory() else { return }
        let url = directory.appendingPathComponent("events.jsonl")
        var payload = fields
        payload["createdAt"] = ISO8601DateFormatter().string(from: Date())
        guard let data = try? JSONEncoder().encode(payload) else { return }
        let line = Data(data + Data("\n".utf8))
        if FileManager.default.fileExists(atPath: url.path),
           let handle = try? FileHandle(forWritingTo: url) {
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: line)
            try? handle.close()
        } else {
            try? line.write(to: url, options: [.atomic])
        }
    }

    private func originAllowed(_ origin: String?) -> Bool {
        guard let origin else { return true }
        guard let url = URL(string: origin), let host = url.host?.lowercased() else { return false }
        return ["127.0.0.1", "localhost", "::1"].contains(host)
    }

    private func sendJSON<T: Encodable>(_ connection: NWConnection, status: Int, value: T, origin: String?) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value) else {
            sendError(connection, status: 500, code: "ENCODING_FAILED", message: "Could not encode daemon response.", origin: origin)
            return
        }
        send(connection, status: status, body: data, contentType: "application/json; charset=utf-8", origin: origin)
    }

    private func sendError(_ connection: NWConnection, status: Int, code: String, message: String, origin: String? = nil) {
        let envelope = APIErrorEnvelope(error: .init(code: code, message: message, traceId: UUID().uuidString))
        let data = (try? JSONEncoder().encode(envelope)) ?? Data("{\"error\":{\"code\":\"UNKNOWN\",\"message\":\"padkeyd error\"}}".utf8)
        send(connection, status: status, body: data, contentType: "application/json; charset=utf-8", origin: origin)
    }

    private func send(_ connection: NWConnection, status: Int, body: Data, contentType: String, origin: String?) {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 400: reason = "Bad Request"
        case 403: reason = "Forbidden"
        case 404: reason = "Not Found"
        case 413: reason = "Payload Too Large"
        case 422: reason = "Unprocessable Entity"
        default: reason = "Internal Server Error"
        }
        var headers = [
            "HTTP/1.1 \(status) \(reason)",
            "Content-Type: \(contentType)",
            "Content-Length: \(body.count)",
            "Connection: close",
            "Cache-Control: no-store",
            "Access-Control-Allow-Methods: GET, POST, OPTIONS",
            "Access-Control-Allow-Headers: Content-Type"
        ]
        if let origin, originAllowed(origin) {
            headers.append("Access-Control-Allow-Origin: \(origin)")
            headers.append("Vary: Origin")
        }
        var response = Data((headers.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        response.append(body)
        connection.send(content: response, completion: .contentProcessed { _ in connection.cancel() })
    }
}

let port = ProcessInfo.processInfo.environment["PADKEYD_PORT"].flatMap(UInt16.init) ?? DaemonDefaults.defaultPort
do {
    let daemon = PadKeyDaemon(port: port)
    try daemon.run()
} catch {
    FileHandle.standardError.write(Data("padkeyd failed: \(error.localizedDescription)\n".utf8))
    exit(1)
}
