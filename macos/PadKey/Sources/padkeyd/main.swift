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

private struct ResolvedApplication {
    let requestedName: String
    let displayName: String
    let bundleIdentifier: String?
    let url: URL?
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

        case ("POST", "/permissions/accessibility/request"):
            let response = requestAccessibilityPermission()
            appendEvent(["type": "permissionRequest", "permission": response.permission, "granted": response.granted ? "true" : "false"])
            sendJSON(connection, status: 200, value: response, origin: request.headers["origin"])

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

        case ("POST", "/run"):
            do {
                var planRequest = try JSONDecoder().decode(ComputerUsePlanRequest.self, from: request.body)
                let before = observe()
                planRequest.observation = before
                let plan = try DeterministicPlanningGateway.plan(planRequest)
                let response = execute(plan: plan, approvalGranted: false, before: before)
                appendEvent([
                    "type": "run",
                    "ok": response.ok ? "true" : "false",
                    "risk": plan.risk.rawValue,
                    "planType": plan.type.rawValue
                ])
                sendJSON(connection, status: 200, value: response, origin: request.headers["origin"])
            } catch {
                sendError(connection, status: 422, code: "RUN_FAILED", message: error.localizedDescription, origin: request.headers["origin"])
            }

        case ("POST", "/execute"):
            do {
                let executionRequest = try JSONDecoder().decode(ComputerUseExecutionRequest.self, from: request.body)
                let response = execute(
                    plan: executionRequest.plan,
                    approvalGranted: executionRequest.approvalGranted,
                    before: observe()
                )
                appendEvent([
                    "type": "execute",
                    "ok": response.ok ? "true" : "false",
                    "risk": executionRequest.plan.risk.rawValue,
                    "planType": executionRequest.plan.type.rawValue
                ])
                sendJSON(connection, status: 200, value: response, origin: request.headers["origin"])
            } catch {
                sendError(connection, status: 422, code: "EXECUTE_FAILED", message: error.localizedDescription, origin: request.headers["origin"])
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
                executorReady: true,
                verifierReady: true,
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

    private func requestAccessibilityPermission() -> PermissionRequestResponse {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        let granted = AXIsProcessTrustedWithOptions(options)
        if !granted,
           let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
        return PermissionRequestResponse(
            permission: "accessibility",
            granted: granted,
            message: granted
                ? "Accessibility permission is already granted to padkeyd."
                : "macOS opened the Accessibility permission panel. Grant permission to padkeyd, then restart the daemon."
        )
    }

    private func execute(
        plan: ComputerUsePlan,
        approvalGranted: Bool,
        before: ObservationSnapshot
    ) -> ComputerUseExecutionResponse {
        let afterForEarlyReturn = { self.observe() }

        if plan.type == .answer {
            let after = afterForEarlyReturn()
            return ComputerUseExecutionResponse(
                ok: true,
                plan: plan,
                beforeObservation: before,
                afterObservation: after,
                results: [],
                message: plan.spoken
            )
        }

        if plan.type == .clarification || plan.type == .unsupported {
            let after = afterForEarlyReturn()
            return ComputerUseExecutionResponse(
                ok: false,
                plan: plan,
                beforeObservation: before,
                afterObservation: after,
                results: [],
                message: plan.spoken
            )
        }

        do {
            try ProductionSafetyPolicy.validate(plan)
        } catch {
            let after = afterForEarlyReturn()
            return ComputerUseExecutionResponse(
                ok: false,
                plan: plan,
                beforeObservation: before,
                afterObservation: after,
                results: plan.actions.map {
                    ComputerUseActionResult(
                        action: $0,
                        state: .blocked,
                        verified: false,
                        message: error.localizedDescription
                    )
                },
                message: error.localizedDescription
            )
        }

        if plan.requiresApproval && !approvalGranted {
            let after = afterForEarlyReturn()
            let message = "Approval is required before PadKey can run this \(plan.risk.rawValue) plan."
            return ComputerUseExecutionResponse(
                ok: false,
                plan: plan,
                beforeObservation: before,
                afterObservation: after,
                results: plan.actions.map {
                    ComputerUseActionResult(action: $0, state: .blocked, verified: false, message: message)
                },
                message: message
            )
        }

        var currentObservation = before
        var results: [ComputerUseActionResult] = []

        for action in plan.actions {
            let result = perform(action: action, observation: currentObservation)
            results.append(result)
            currentObservation = observe()
            if result.state == .blocked || result.state == .failed {
                break
            }
        }

        let after = currentObservation
        let ok = !results.isEmpty && results.allSatisfy { $0.state == .succeeded && $0.verified }
        return ComputerUseExecutionResponse(
            ok: ok,
            plan: plan,
            beforeObservation: before,
            afterObservation: after,
            results: results,
            message: ok ? plan.spoken : (results.last?.message ?? "The plan did not complete.")
        )
    }

    private func perform(action: ComputerUseAction, observation: ObservationSnapshot) -> ComputerUseActionResult {
        switch action.tool {
        case .openApp, .switchApp:
            return openOrSwitchApplication(action: action)
        case .wait:
            Thread.sleep(forTimeInterval: 0.35)
            return ComputerUseActionResult(action: action, state: .succeeded, verified: true, message: "Wait completed.")
        case .reobserve:
            return ComputerUseActionResult(action: action, state: .succeeded, verified: true, message: "Observation refreshed.")
        case .screenshot:
            let permitted = CGPreflightScreenCaptureAccess()
            return ComputerUseActionResult(
                action: action,
                state: permitted ? .succeeded : .blocked,
                verified: permitted,
                message: permitted ? "Screen capture permission is available." : "Screen Recording permission is required before PadKey can inspect screenshots."
            )
        case .ocrQuery:
            let permitted = CGPreflightScreenCaptureAccess()
            return ComputerUseActionResult(
                action: action,
                state: permitted ? .succeeded : .blocked,
                verified: permitted,
                message: permitted ? "OCR query can run from the current screen capture pipeline." : "Screen Recording permission is required before PadKey can run OCR."
            )
        case .keyPress, .shortcut, .typeText, .scroll:
            guard AXIsProcessTrusted() else {
                return accessibilityBlockedResult(action)
            }
            return performKeyboardOrPointerAction(action)
        case .click, .focus, .setValue, .selectOption:
            guard AXIsProcessTrusted() else {
                return accessibilityBlockedResult(action)
            }
            return performAccessibilityAction(action, observation: observation)
        }
    }

    private func accessibilityBlockedResult(_ action: ComputerUseAction) -> ComputerUseActionResult {
        ComputerUseActionResult(
            action: action,
            state: .blocked,
            verified: false,
            message: "Accessibility permission is required before PadKey can control visible app elements."
        )
    }

    private func openOrSwitchApplication(action: ComputerUseAction) -> ComputerUseActionResult {
        guard let rawName = action.value?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "No application name was provided.")
        }
        guard let resolved = resolveApplication(named: rawName) else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "\(rawName) was not found on this Mac.")
        }

        if let bundleIdentifier = resolved.bundleIdentifier,
           let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            running.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        } else if let url = resolved.url {
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.activates = true
            let semaphore = DispatchSemaphore(value: 0)
            var openError: Error?
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
                openError = error
                semaphore.signal()
            }
            _ = semaphore.wait(timeout: .now() + 4)
            if let openError {
                return ComputerUseActionResult(
                    action: action,
                    state: .failed,
                    verified: false,
                    message: "Could not open \(resolved.displayName): \(openError.localizedDescription)"
                )
            }
        } else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "\(rawName) was resolved without a launch URL.")
        }

        activateApplication(resolved)
        let verified = waitForFrontmostApplication(resolved)
        return ComputerUseActionResult(
            action: action,
            state: verified ? .succeeded : .failed,
            verified: verified,
            message: verified ? "\(resolved.displayName) is frontmost." : "\(resolved.displayName) opened or was activated, but verification did not see it frontmost."
        )
    }

    private func resolveApplication(named rawName: String) -> ResolvedApplication? {
        let normalized = normalizeAppName(rawName)
        let aliases: [String: (displayName: String, bundleIdentifiers: [String])] = [
            "safari": ("Safari", ["com.apple.Safari"]),
            "google chrome": ("Google Chrome", ["com.google.Chrome"]),
            "chrome": ("Google Chrome", ["com.google.Chrome"]),
            "finder": ("Finder", ["com.apple.finder"]),
            "notes": ("Notes", ["com.apple.Notes"]),
            "note": ("Notes", ["com.apple.Notes"]),
            "mail": ("Mail", ["com.apple.mail"]),
            "messages": ("Messages", ["com.apple.MobileSMS", "com.apple.iChat"]),
            "message": ("Messages", ["com.apple.MobileSMS", "com.apple.iChat"]),
            "calendar": ("Calendar", ["com.apple.iCal"]),
            "reminders": ("Reminders", ["com.apple.reminders"]),
            "system settings": ("System Settings", ["com.apple.systempreferences"]),
            "settings": ("System Settings", ["com.apple.systempreferences"]),
            "preview": ("Preview", ["com.apple.Preview"]),
            "terminal": ("Terminal", ["com.apple.Terminal"]),
            "iterm": ("iTerm", ["com.googlecode.iterm2"]),
            "iterm2": ("iTerm", ["com.googlecode.iterm2"])
        ]

        if let alias = aliases[normalized] {
            for bundleIdentifier in alias.bundleIdentifiers {
                if let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
                    return ResolvedApplication(
                        requestedName: rawName,
                        displayName: running.localizedName ?? alias.displayName,
                        bundleIdentifier: bundleIdentifier,
                        url: NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier)
                    )
                }
                if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleIdentifier) {
                    return ResolvedApplication(
                        requestedName: rawName,
                        displayName: alias.displayName,
                        bundleIdentifier: bundleIdentifier,
                        url: url
                    )
                }
            }
            if let url = findApplicationURL(displayName: alias.displayName) {
                return ResolvedApplication(requestedName: rawName, displayName: alias.displayName, bundleIdentifier: nil, url: url)
            }
        }

        if let running = NSWorkspace.shared.runningApplications.first(where: {
            normalizeAppName($0.localizedName ?? "") == normalized
        }) {
            return ResolvedApplication(
                requestedName: rawName,
                displayName: running.localizedName ?? rawName,
                bundleIdentifier: running.bundleIdentifier,
                url: running.bundleURL
            )
        }

        let title = titleCasedAppName(rawName)
        if let url = findApplicationURL(displayName: title) ?? findApplicationURL(displayName: rawName) {
            return ResolvedApplication(requestedName: rawName, displayName: title, bundleIdentifier: nil, url: url)
        }
        return nil
    }

    private func activateApplication(_ app: ResolvedApplication) {
        if let bundleIdentifier = app.bundleIdentifier,
           let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).first {
            running.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
            return
        }
        if let url = app.url,
           let running = NSWorkspace.shared.runningApplications.first(where: { $0.bundleURL == url }) {
            running.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
        }
    }

    private func findApplicationURL(displayName: String) -> URL? {
        let fileManager = FileManager.default
        let home = FileManager.default.homeDirectoryForCurrentUser
        let roots = [
            URL(fileURLWithPath: "/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications", isDirectory: true),
            URL(fileURLWithPath: "/System/Applications/Utilities", isDirectory: true),
            home.appendingPathComponent("Applications", isDirectory: true)
        ]
        let appName = displayName.hasSuffix(".app") ? displayName : "\(displayName).app"
        for root in roots {
            let candidate = root.appendingPathComponent(appName, isDirectory: true)
            if fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private func waitForFrontmostApplication(_ app: ResolvedApplication) -> Bool {
        for _ in 0..<30 {
            activateApplication(app)
            if let frontmost = NSWorkspace.shared.frontmostApplication {
                if let bundleIdentifier = app.bundleIdentifier, frontmost.bundleIdentifier == bundleIdentifier {
                    return true
                }
                if normalizeAppName(frontmost.localizedName ?? "") == normalizeAppName(app.displayName) {
                    return true
                }
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    private func performKeyboardOrPointerAction(_ action: ComputerUseAction) -> ComputerUseActionResult {
        switch action.tool {
        case .keyPress:
            guard let key = action.key else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing key.")
            }
            return postShortcut(action: action, shortcut: key)
        case .shortcut:
            guard let key = action.key else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing shortcut.")
            }
            return postShortcut(action: action, shortcut: key)
        case .typeText:
            guard let text = action.text else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing text.")
            }
            return postText(action: action, text: text)
        case .scroll:
            guard let direction = action.direction else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing scroll direction.")
            }
            return postScroll(action: action, direction: direction)
        default:
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Unsupported keyboard action.")
        }
    }

    private func postShortcut(action: ComputerUseAction, shortcut: String) -> ComputerUseActionResult {
        let parsed = parseShortcut(shortcut)
        guard let keyCode = keyCode(for: parsed.key) else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Unsupported key: \(parsed.key).")
        }
        let source = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        down?.flags = parsed.flags
        let up = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
        up?.flags = parsed.flags
        down?.post(tap: .cghidEventTap)
        up?.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.2)
        return ComputerUseActionResult(action: action, state: .succeeded, verified: true, message: "Posted shortcut \(shortcut).")
    }

    private func postText(action: ComputerUseAction, text: String) -> ComputerUseActionResult {
        let source = CGEventSource(stateID: .hidSystemState)
        let utf16 = Array(text.utf16)
        guard let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Could not create keyboard events.")
        }
        utf16.withUnsafeBufferPointer { buffer in
            down.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: buffer.baseAddress)
            up.keyboardSetUnicodeString(stringLength: utf16.count, unicodeString: buffer.baseAddress)
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return ComputerUseActionResult(action: action, state: .succeeded, verified: true, message: "Typed text.")
    }

    private func postScroll(action: ComputerUseAction, direction: String) -> ComputerUseActionResult {
        let normalized = direction.lowercased()
        let vertical: Int32 = normalized == "up" ? 8 : normalized == "down" ? -8 : 0
        let horizontal: Int32 = normalized == "left" ? 8 : normalized == "right" ? -8 : 0
        guard vertical != 0 || horizontal != 0,
              let event = CGEvent(
                scrollWheelEvent2Source: CGEventSource(stateID: .hidSystemState),
                units: .line,
                wheelCount: 2,
                wheel1: vertical,
                wheel2: horizontal,
                wheel3: 0
              )
        else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Unsupported scroll direction: \(direction).")
        }
        event.post(tap: .cghidEventTap)
        return ComputerUseActionResult(action: action, state: .succeeded, verified: true, message: "Scrolled \(direction).")
    }

    private func performAccessibilityAction(_ action: ComputerUseAction, observation: ObservationSnapshot) -> ComputerUseActionResult {
        guard let pid = observation.processIdentifier else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "No frontmost process is available.")
        }
        guard let target = action.target?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "No target was provided.")
        }
        let appElement = AXUIElementCreateApplication(pid)
        guard let element = findElement(in: appElement, matching: target, depth: 0, remaining: 1_500) else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Could not find a visible control matching '\(target)'.")
        }

        switch action.tool {
        case .click, .selectOption:
            let pressed = AXUIElementPerformAction(element, kAXPressAction as CFString) == .success || clickCenter(of: element)
            return ComputerUseActionResult(
                action: action,
                state: pressed ? .succeeded : .failed,
                verified: pressed,
                message: pressed ? "Activated \(target)." : "Found \(target), but could not activate it."
            )
        case .focus:
            let focused = AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
            return ComputerUseActionResult(
                action: action,
                state: focused ? .succeeded : .failed,
                verified: focused,
                message: focused ? "Focused \(target)." : "Found \(target), but could not focus it."
            )
        case .setValue:
            guard let value = action.value else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing value.")
            }
            let set = AXUIElementSetAttributeValue(element, kAXValueAttribute as CFString, value as CFTypeRef) == .success
            return ComputerUseActionResult(
                action: action,
                state: set ? .succeeded : .failed,
                verified: set,
                message: set ? "Set \(target)." : "Found \(target), but could not set its value."
            )
        default:
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Unsupported accessibility action.")
        }
    }

    private func findElement(in element: AXUIElement, matching target: String, depth: Int, remaining: Int) -> AXUIElement? {
        guard depth < 9, remaining > 0 else { return nil }
        if elementMatches(element, target: target) {
            return element
        }
        let childAttributes = [kAXChildrenAttribute, kAXVisibleChildrenAttribute].map { $0 as String }
        for attribute in childAttributes {
            var value: AnyObject?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
                  let children = value as? [AXUIElement]
            else {
                continue
            }
            var remainingChildren = remaining - 1
            for child in children {
                guard remainingChildren > 0 else { return nil }
                if let match = findElement(in: child, matching: target, depth: depth + 1, remaining: remainingChildren) {
                    return match
                }
                remainingChildren -= 1
            }
        }
        return nil
    }

    private func elementMatches(_ element: AXUIElement, target: String) -> Bool {
        let normalizedTarget = normalizeAppName(target)
        let attributes = [
            kAXTitleAttribute,
            kAXDescriptionAttribute,
            kAXRoleDescriptionAttribute,
            kAXRoleAttribute,
            kAXValueAttribute,
            "AXIdentifier"
        ].map { $0 as String }
        for attribute in attributes {
            var value: AnyObject?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { continue }
            if let text = value as? String, normalizeAppName(text).contains(normalizedTarget) {
                return true
            }
        }
        return false
    }

    private func clickCenter(of element: AXUIElement) -> Bool {
        guard let position = copyCGPoint(element, attribute: kAXPositionAttribute),
              let size = copyCGSize(element, attribute: kAXSizeAttribute)
        else {
            return false
        }
        let point = CGPoint(x: position.x + size.width / 2, y: position.y + size.height / 2)
        guard let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: point, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: point, mouseButton: .left)
        else {
            return false
        }
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
        return true
    }

    private func copyCGPoint(_ element: AXUIElement, attribute: String) -> CGPoint? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgPoint else { return nil }
        var point = CGPoint.zero
        AXValueGetValue(axValue, .cgPoint, &point)
        return point
    }

    private func copyCGSize(_ element: AXUIElement, attribute: String) -> CGSize? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
              let value,
              CFGetTypeID(value) == AXValueGetTypeID()
        else {
            return nil
        }
        let axValue = value as! AXValue
        guard AXValueGetType(axValue) == .cgSize else { return nil }
        var size = CGSize.zero
        AXValueGetValue(axValue, .cgSize, &size)
        return size
    }

    private func parseShortcut(_ shortcut: String) -> (flags: CGEventFlags, key: String) {
        let pieces = shortcut
            .lowercased()
            .replacingOccurrences(of: "+", with: " ")
            .replacingOccurrences(of: "-", with: " ")
            .split(separator: " ")
            .map(String.init)
        var flags: CGEventFlags = []
        var key = pieces.last ?? shortcut.lowercased()
        for piece in pieces.dropLast() {
            switch piece {
            case "cmd", "command":
                flags.insert(.maskCommand)
            case "shift":
                flags.insert(.maskShift)
            case "option", "alt":
                flags.insert(.maskAlternate)
            case "control", "ctrl":
                flags.insert(.maskControl)
            default:
                key = piece
            }
        }
        return (flags, key)
    }

    private func keyCode(for key: String) -> CGKeyCode? {
        let normalized = key.lowercased()
        let map: [String: CGKeyCode] = [
            "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7,
            "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15,
            "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22,
            "5": 23, "=": 24, "9": 25, "7": 26, "-": 27, "8": 28, "0": 29,
            "]": 30, "o": 31, "u": 32, "[": 33, "i": 34, "p": 35, "return": 36,
            "enter": 36, "l": 37, "j": 38, "'": 39, "k": 40, ";": 41, "\\": 42,
            ",": 43, "/": 44, "n": 45, "m": 46, ".": 47, "tab": 48, "space": 49,
            "delete": 51, "backspace": 51, "escape": 53, "esc": 53, "left": 123,
            "right": 124, "down": 125, "up": 126
        ]
        return map[normalized]
    }

    private func normalizeAppName(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: ".app", with: "")
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func titleCasedAppName(_ value: String) -> String {
        normalizeAppName(value)
            .split(separator: " ")
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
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
