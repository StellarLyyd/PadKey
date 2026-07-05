import AppKit
import ApplicationServices
import CoreGraphics
import Foundation
import ImageIO
import Network
import PadKeyDaemonCore
import UniformTypeIdentifiers
import Vision

private enum ScreenInspectionError: LocalizedError {
    case permissionRequired
    case noTextRecognized

    var errorDescription: String? {
        switch self {
        case .permissionRequired:
            return "Screen Recording permission is required before PadKey can inspect the screen."
        case .noTextRecognized:
            return "PadKey could not recognize readable text on the current screen."
        }
    }
}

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

private struct LocalVisualPlannerRequest: Codable {
    var model: String
    var prompt: String
    var stream: Bool
    var format: String
    var images: [String]?
}

private struct LocalVisualPlannerResponse: Codable {
    var response: String
}

private struct LocalModelTagsResponse: Codable {
    struct Model: Codable {
        var name: String
    }

    var models: [Model]
}

private struct ModelPlanDraft: Codable {
    var type: String?
    var spoken: String?
    var actions: [ModelActionDraft]?
    var reason: String?
    var options: [String]?
}

private struct ModelActionDraft: Codable {
    var tool: String
    var target: String?
    var text: String?
    var value: String?
    var key: String?
    var direction: String?
    var x: Double?
    var y: Double?
    var endX: Double?
    var endY: Double?
}

private struct VisualPlannerFailureContext: Codable {
    var failedTool: ComputerUseActionTool
    var failedTarget: String?
    var failedValue: String?
    var failedMessage: String
    var priorResults: [String]
}

private final class PadKeyDaemon {
    private let startedAt = Date()
    private let port: UInt16
    private let queue = DispatchQueue(label: "com.stellarlyyd.padkeyd.listener", qos: .userInitiated)
    private var listener: NWListener?
    private var listenerReady = false
    private var lastFailure: String?
    private let visualPlannerURL = URL(string: ProcessInfo.processInfo.environment["PADKEY_LOCAL_PLANNER_URL"] ?? "http://127.0.0.1:11434/api/generate")
    private let visualPlannerModelOverride = ProcessInfo.processInfo.environment["PADKEY_LOCAL_PLANNER_MODEL"]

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
                let plan = try plan(for: planRequest)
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
                let plan = try plan(for: planRequest)
                let response = execute(
                    plan: plan,
                    approvalGranted: false,
                    before: before,
                    instruction: planRequest.instruction,
                    accessMode: planRequest.accessMode
                )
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

        case ("POST", "/loop"):
            do {
                let planRequest = try JSONDecoder().decode(ComputerUsePlanRequest.self, from: request.body)
                let response = runLoop(for: planRequest)
                appendEvent([
                    "type": "loop",
                    "ok": response.ok ? "true" : "false",
                    "state": response.finalState.rawValue,
                    "turns": "\(response.turns.count)"
                ])
                sendJSON(connection, status: 200, value: response, origin: request.headers["origin"])
            } catch {
                sendError(connection, status: 422, code: "LOOP_FAILED", message: error.localizedDescription, origin: request.headers["origin"])
            }

        case ("POST", "/loop/audit"):
            do {
                let planRequest = try JSONDecoder().decode(ComputerUsePlanRequest.self, from: request.body)
                let loop = runLoop(for: planRequest)
                let response = ComputerUseAuditedLoopResponse(
                    loop: loop,
                    report: ComputerUseLoopAuditor.audit(loop)
                )
                appendEvent([
                    "type": "loopAudit",
                    "ok": loop.ok ? "true" : "false",
                    "state": loop.finalState.rawValue,
                    "failures": response.report.failureKinds.map(\.rawValue).joined(separator: ",")
                ])
                sendJSON(connection, status: 200, value: response, origin: request.headers["origin"])
            } catch {
                sendError(connection, status: 422, code: "LOOP_AUDIT_FAILED", message: error.localizedDescription, origin: request.headers["origin"])
            }

        case ("POST", "/execute"):
            do {
                let executionRequest = try JSONDecoder().decode(ComputerUseExecutionRequest.self, from: request.body)
                let response = execute(
                    plan: executionRequest.plan,
                    approvalGranted: executionRequest.approvalGranted,
                    before: observe(),
                    instruction: executionRequest.plan.spoken,
                    accessMode: .approveForMe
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
        let screenAllowed = CGPreflightScreenCaptureAccess()
        let ocrText: [ComputerUseVisibleTextObservation]
        if screenAllowed {
            ocrText = (try? recognizedScreenTextObservations()) ?? []
        } else {
            ocrText = []
        }
        let ocrSummary = screenAllowed
            ? (ocrText.isEmpty
                ? "Screen capture is permitted; OCR recognized no readable text in this snapshot."
                : ocrText.prefix(12).map(\.text).joined(separator: " | "))
            : nil
        return ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: name,
            bundleIdentifier: bundleIdentifier,
            processIdentifier: pid,
            supportTier: tier,
            accessibilityElementCount: ax?.count,
            focusedElementDescription: ax?.focusedDescription,
            screenRecordingGranted: screenAllowed,
            ocrSummary: ocrSummary,
            windowList: visibleWindowList(limit: 40),
            focusedWindowAXTree: pid.map { focusedWindowAccessibilityTree(pid: $0, limit: 90) } ?? ["No frontmost process is available."],
            screenshot: screenshotObservation(),
            ocrText: ocrText,
            clipboardText: boundedClipboardText()
        )
    }

    private func plan(for request: ComputerUsePlanRequest) throws -> ComputerUsePlan {
        if let observation = request.observation,
           shouldTryVisualPlanner(instruction: request.instruction),
           let visualPlan = localVisualModelPlan(
                instruction: request.instruction,
                accessMode: request.accessMode,
                observation: observation,
                failure: nil
           ) {
            return visualPlan
        }
        return try DeterministicPlanningGateway.plan(request)
    }

    private func shouldTryVisualPlanner(instruction: String) -> Bool {
        if ProcessInfo.processInfo.environment["PADKEY_DISABLE_VISUAL_PLANNER"] == "1" {
            return false
        }
        if ProcessInfo.processInfo.environment["PADKEY_VISUAL_PLANNER_FIRST"] == "1" {
            return true
        }
        let lower = instruction.lowercased()
        let conversational = ["hello", "hi", "hey", "no", "nope", "cancel", "stop", "never mind", "nevermind"]
            .contains(lower.trimmingCharacters(in: .whitespacesAndNewlines))
        return !conversational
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

    private func localVisualModelPlan(
        instruction: String,
        accessMode: PadKeyAccessModeName,
        observation: ObservationSnapshot,
        failure: VisualPlannerFailureContext?
    ) -> ComputerUsePlan? {
        guard let visualPlannerURL else { return nil }
        let prompt = visualPlannerPrompt(
            instruction: instruction,
            observation: observation,
            axSummary: observation.focusedWindowAXTree.isEmpty
                ? (observation.processIdentifier.map { accessibilityTreeSummary(pid: $0, limit: 90) } ?? ["No frontmost process is available."])
                : observation.focusedWindowAXTree,
            failure: failure
        )
        let model = selectedVisualPlannerModel()
        let payload = LocalVisualPlannerRequest(
            model: model,
            prompt: prompt,
            stream: false,
            format: "json",
            images: shouldSendScreenImage(to: model) ? captureScreenImageBase64().map { [$0] } : nil
        )
        guard let body = try? JSONEncoder().encode(payload) else { return nil }

        var request = URLRequest(url: visualPlannerURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 8
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 10
        let session = URLSession(configuration: configuration)
        let semaphore = DispatchSemaphore(value: 0)
        var output: Result<Data, Error>?
        session.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                output = .failure(error)
                return
            }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let data else {
                output = .failure(NSError(domain: "padkeyd.visualPlanner", code: 1))
                return
            }
            output = .success(data)
        }.resume()

        guard semaphore.wait(timeout: .now() + 10) == .success,
              let data = try? output?.get(),
              let envelope = try? JSONDecoder().decode(LocalVisualPlannerResponse.self, from: data),
              let json = extractJSONObject(from: envelope.response),
              let draft = try? JSONDecoder().decode(ModelPlanDraft.self, from: Data(json.utf8))
        else {
            return nil
        }

        return typedPlan(
            from: draft,
            instruction: instruction,
            accessMode: accessMode,
            observation: observation,
            fallbackReason: failure == nil ? "Local visual model planner" : "Local visual model recovery planner"
        )
    }

    private func visualPlannerPrompt(
        instruction: String,
        observation: ObservationSnapshot,
        axSummary: [String],
        failure: VisualPlannerFailureContext?
    ) -> String {
        let failureText: String
        if let failure,
           let data = try? JSONEncoder().encode(failure),
           let text = String(data: data, encoding: .utf8) {
            failureText = text
        } else {
            failureText = "none"
        }

        return """
        You are PadKey's local Mac computer-use planner. You receive the user's natural voice instruction, the current app context, an Accessibility tree summary, and an attached screenshot when screen capture is available.

        Return only valid JSON. Do not include Markdown. Do not explain your reasoning.

        JSON shape:
        {"type":"answer|clarification|actionPlan|multiStepPlan|unsupported","spoken":"short user-facing response","actions":[{"tool":"focusElement|setElementValue|activateElement|moveMouse|click|doubleClick|rightClick|drag|scroll|typeText|pressKey|pressKeyCombo|openApp|switchApp|quitApp|moveResizeWindow|wait|reobserve","target":"optional visible control text","text":"optional typed text","value":"optional app name, field value, or placement","key":"optional key or key combo","direction":"optional scroll direction","x":0.5,"y":0.5,"endX":0.75,"endY":0.75}],"reason":"short reason","options":["optional clarifying choices"]}

        Hard constraints:
        - Never invent tools outside the allowed tool list.
        - Prefer visible Accessibility targets by exact label when clicking.
        - If no stable Accessibility target exists but the control is visible in the screenshot, use moveMouse, click, doubleClick, rightClick, or drag with x/y coordinates.
        - Prefer normalized coordinates from 0.0 to 1.0 relative to the attached screenshot/main display. Use endX/endY only for drag.
        - Browser navigation must be composed as pressKeyCombo command+l, typeText URL or search URL, then pressKey return.
        - New windows must be composed as pressKeyCombo command+n, then wait.
        - Window layout must use moveResizeWindow with value leftHalf, rightHalf, or full.
        - Reading, screenshots, OCR, and clipboard are perception inputs, not action tools. Use reobserve when you need fresh perception.
        - If the instruction would send, submit, call, buy, delete, upload, post, publish, install, use Terminal, enter credentials, or handle payment/medical content, return a clarification or a plan that will require approval; do not hide risk.
        - If the current app cannot be controlled from the available context, return unsupported or clarification.
        - Keep plans under 16 actions.

        User instruction: \(instruction)

        Current app:
        - name: \(observation.frontmostAppName)
        - bundle: \(observation.bundleIdentifier ?? "unknown")
        - support tier: \(observation.supportTier.rawValue)
        - focused element: \(observation.focusedElementDescription ?? "none")
        - screen recording granted: \(observation.screenRecordingGranted)

        Window list:
        \(observation.windowList.prefix(20).map { window in
            let frame = window.frame.map { "x=\(Int($0.x)) y=\(Int($0.y)) w=\(Int($0.width)) h=\(Int($0.height))" } ?? "frame=unknown"
            return "- owner=\(window.ownerName) title=\(window.title ?? "untitled") pid=\(window.processIdentifier.map(String.init) ?? "unknown") \(frame)"
        }.joined(separator: "\n"))

        Screenshot:
        \(observation.screenshot.map { "captured=\($0.captured) width=\($0.width) height=\($0.height) byteEstimate=\($0.byteEstimate) display=\($0.displayName ?? "unknown")" } ?? "not captured")

        OCR text:
        \(observation.ocrText.prefix(40).map { "- \($0.text) @ x=\(String(format: "%.3f", $0.centerX)) y=\(String(format: "%.3f", $0.centerY)) confidence=\(String(format: "%.2f", $0.confidence))" }.joined(separator: "\n"))

        Clipboard:
        \(observation.clipboardText ?? "empty or unavailable")

        Previous failed action, if any:
        \(failureText)

        Accessibility summary:
        \(axSummary.joined(separator: "\n"))
        """
    }

    private func typedPlan(
        from draft: ModelPlanDraft,
        instruction: String,
        accessMode: PadKeyAccessModeName,
        observation: ObservationSnapshot,
        fallbackReason: String
    ) -> ComputerUsePlan? {
        let type = draft.type.flatMap(ComputerUsePlanType.init(rawValue:)) ?? .multiStepPlan
        let actions = (draft.actions ?? []).compactMap { draftAction -> ComputerUseAction? in
            guard let tool = ComputerUseActionTool(rawValue: draftAction.tool) else { return nil }
            return ComputerUseAction(
                tool: tool,
                target: draftAction.target?.nilIfBlank,
                text: draftAction.text?.nilIfBlank,
                value: draftAction.value?.nilIfBlank,
                key: draftAction.key?.nilIfBlank,
                direction: draftAction.direction?.nilIfBlank,
                x: draftAction.x,
                y: draftAction.y,
                endX: draftAction.endX,
                endY: draftAction.endY
            )
        }
        let spoken = draft.spoken?.nilIfBlank ?? "I found a local visual plan for this screen."
        let risk = ProductionSafetyPolicy.risk(for: instruction, actions: actions)
        let requiresApproval = ProductionSafetyPolicy.requiresHardConfirmation(
            instruction: instruction,
            actions: actions
        ) || ProductionSafetyPolicy.requiresApproval(
            mode: accessMode,
            risk: risk,
            supportTier: observation.supportTier
        )
        var plan = ComputerUsePlan(
            type: type,
            spoken: spoken,
            actions: actions,
            options: draft.options ?? [],
            risk: risk,
            requiresApproval: requiresApproval,
            supportTier: observation.supportTier,
            reason: "\(fallbackReason): \(draft.reason?.nilIfBlank ?? "model returned typed JSON")"
        )
        plan.visualContract = ComputerUseVisualActionContractBuilder.contract(
            for: plan,
            observation: observation
        )
        do {
            try ProductionSafetyPolicy.validate(plan)
            return plan
        } catch {
            appendEvent([
                "type": "visualPlanRejected",
                "error": error.localizedDescription,
                "instruction": instruction
            ])
            return nil
        }
    }

    private func selectedVisualPlannerModel() -> String {
        if let override = visualPlannerModelOverride?.nilIfBlank {
            return override
        }
        let installed = installedLocalModelNames()
        let preferred = ["gemma4:12b-mlx", "qwen3:4b", "qwen2.5-coder:7b", "llava:latest"]
        if let match = preferred.first(where: installed.contains) {
            return match
        }
        return installed.first ?? "llava:latest"
    }

    private func installedLocalModelNames() -> [String] {
        guard let tagsURL = URL(string: "http://127.0.0.1:11434/api/tags") else { return [] }
        var request = URLRequest(url: tagsURL)
        request.timeoutInterval = 2

        let semaphore = DispatchSemaphore(value: 0)
        var names: [String] = []
        URLSession.shared.dataTask(with: request) { data, response, _ in
            defer { semaphore.signal() }
            guard let http = response as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let data,
                  let tags = try? JSONDecoder().decode(LocalModelTagsResponse.self, from: data)
            else {
                return
            }
            names = tags.models.map(\.name)
        }.resume()
        _ = semaphore.wait(timeout: .now() + 2)
        return names
    }

    private func shouldSendScreenImage(to model: String) -> Bool {
        if ProcessInfo.processInfo.environment["PADKEY_LOCAL_PLANNER_SEND_IMAGES"] == "1" {
            return true
        }
        let lower = model.lowercased()
        return lower.contains("llava")
            || lower.contains("vision")
            || lower.contains("qwen2.5vl")
            || lower.contains("qwen-vl")
            || lower.contains("moondream")
            || lower.contains("bakllava")
    }

    private func extractJSONObject(from response: String) -> String? {
        guard let start = response.firstIndex(of: "{"),
              let end = response.lastIndex(of: "}"),
              start <= end
        else {
            return nil
        }
        return String(response[start...end])
    }

    private func captureScreenImage() -> CGImage? {
        guard CGPreflightScreenCaptureAccess() else { return nil }
        return CGDisplayCreateImage(CGMainDisplayID())
    }

    private func screenshotObservation() -> ComputerUseScreenshotObservation? {
        guard let image = captureScreenImage() else { return nil }
        return ComputerUseScreenshotObservation(
            captured: true,
            width: image.width,
            height: image.height,
            byteEstimate: image.bytesPerRow * image.height,
            displayName: NSScreen.main?.localizedName
        )
    }

    private func captureScreenImageBase64() -> String? {
        guard let image = captureScreenImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            return nil
        }
        let options = [kCGImageDestinationLossyCompressionQuality: 0.62] as CFDictionary
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return (data as Data).base64EncodedString()
    }

    private func recognizedScreenTextLines() throws -> [String] {
        let lines = try recognizedScreenTextObservations()
            .map(\.text)
        guard !lines.isEmpty else {
            throw ScreenInspectionError.noTextRecognized
        }
        return lines
    }

    private func recognizedScreenTextObservations() throws -> [ComputerUseVisibleTextObservation] {
        guard let image = captureScreenImage() else {
            throw ScreenInspectionError.permissionRequired
        }
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.recognitionLanguages = ["en-US"]
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try handler.perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let candidate = observation.topCandidates(1).first else { return nil }
            let text = cleanRecognizedLine(candidate.string)
            guard !text.isEmpty else { return nil }
            return ComputerUseVisibleTextObservation(
                text: text,
                normalizedBoundingBox: PadKeyRect(observation.boundingBox),
                confidence: Double(candidate.confidence)
            )
        }
    }

    private func cleanRecognizedLine(_ line: String) -> String {
        line
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func boundedText(_ text: String, limit: Int) -> String {
        guard text.count > limit else { return text }
        return "\(String(text.prefix(limit)))..."
    }

    private func boundedClipboardText() -> String? {
        guard let text = NSPasteboard.general.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty
        else {
            return nil
        }
        return boundedText(text, limit: 600)
    }

    private func visibleWindowList(limit: Int) -> [ComputerUseWindowObservation] {
        guard let raw = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }
        return raw.prefix(limit).map { info in
            let owner = info[kCGWindowOwnerName as String] as? String ?? "Unknown"
            let title = (info[kCGWindowName as String] as? String)?.nilIfBlank
            let pid = (info[kCGWindowOwnerPID as String] as? NSNumber).map { Int32(truncating: $0) }
            let isOnScreen = (info[kCGWindowIsOnscreen as String] as? NSNumber)?.boolValue ?? true
            let frame = rectFromWindowBounds(info[kCGWindowBounds as String]).map(PadKeyRect.init)
            return ComputerUseWindowObservation(
                ownerName: owner,
                title: title,
                processIdentifier: pid,
                frame: frame,
                isOnScreen: isOnScreen
            )
        }
    }

    private func rectFromWindowBounds(_ value: Any?) -> CGRect? {
        guard let dictionary = value as? [String: Any] else { return nil }
        var rect = CGRect.zero
        guard CGRectMakeWithDictionaryRepresentation(dictionary as CFDictionary, &rect) else { return nil }
        return rect
    }

    private func execute(
        plan: ComputerUsePlan,
        approvalGranted: Bool,
        before: ObservationSnapshot,
        instruction: String? = nil,
        accessMode: PadKeyAccessModeName = .approveForMe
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

        let hardConfirmInstruction = instruction ?? plan.spoken
        if ProductionSafetyPolicy.requiresHardConfirmation(instruction: hardConfirmInstruction, actions: plan.actions),
           !approvalGranted {
            let after = afterForEarlyReturn()
            let message = "Approval is required before PadKey can run this hard-confirm action."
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
                        message: message,
                        failureKind: .approvalRequired
                    )
                },
                message: message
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
                    ComputerUseActionResult(action: $0, state: .blocked, verified: false, message: message, failureKind: .approvalRequired)
                },
                message: message
            )
        }

        var currentObservation = before
        var results: [ComputerUseActionResult] = []
        var pendingActions = plan.actions
        var recoveryAttempts = 0
        var seenRecoverySignatures = Set<String>()

        while !pendingActions.isEmpty && results.count < 24 {
            let action = pendingActions.removeFirst()
            let result = perform(action: action, observation: currentObservation)
            results.append(result)
            currentObservation = observe()
            if result.state == .blocked || result.state == .failed {
                guard recoveryAttempts < 2,
                      let instruction,
                      let recoveryActions = recoveryActions(
                        for: result,
                        originalInstruction: instruction,
                        accessMode: accessMode,
                        approvalGranted: approvalGranted,
                        observation: currentObservation,
                        previousResults: results
                      ),
                      !recoveryActions.isEmpty
                else {
                    break
                }

                let signature = recoveryActions.map(actionSignature).joined(separator: "|")
                guard !seenRecoverySignatures.contains(signature) else {
                    break
                }
                seenRecoverySignatures.insert(signature)
                recoveryAttempts += 1
                let recoveryMarker = ComputerUseAction(tool: .reobserve)
                results.append(ComputerUseActionResult(
                    action: recoveryMarker,
                    state: .succeeded,
                    verified: true,
                    message: "Recovery \(recoveryAttempts): re-observed the screen and queued \(recoveryActions.count) corrective action(s)."
                ))
                pendingActions = recoveryActions + pendingActions
            }
        }

        let after = currentObservation
        let executableResults = results.filter { $0.action.tool != .reobserve || $0.message.hasPrefix("Recovery") == false }
        let ok = !executableResults.isEmpty && executableResults.allSatisfy { $0.state == .succeeded && $0.verified }
        return ComputerUseExecutionResponse(
            ok: ok,
            plan: plan,
            beforeObservation: before,
            afterObservation: after,
            results: results,
            message: ok ? plan.spoken : (results.last?.message ?? "The plan did not complete.")
        )
    }

    private func runLoop(for request: ComputerUsePlanRequest, maxTurns: Int = 4) -> ComputerUseLoopResponse {
        let startedAt = Date()
        var turns: [ComputerUseLoopTurn] = []
        var currentObservation = observe()
        var seenContextOnlySignatures = Set<String>()

        for turnIndex in 1...maxTurns {
            var turnRequest = request
            turnRequest.observation = currentObservation

            let plan: ComputerUsePlan
            do {
                plan = try self.plan(for: turnRequest)
            } catch {
                return ComputerUseLoopResponse(
                    ok: false,
                    instruction: request.instruction,
                    accessMode: request.accessMode,
                    startedAt: startedAt,
                    finishedAt: Date(),
                    finalState: .failed,
                    turns: turns,
                    message: error.localizedDescription
                )
            }

            if plan.type == .answer {
                turns.append(ComputerUseLoopTurn(
                    index: turnIndex,
                    observation: currentObservation,
                    plan: plan,
                    state: .answered,
                    message: plan.spoken
                ))
                return ComputerUseLoopResponse(
                    ok: true,
                    instruction: request.instruction,
                    accessMode: request.accessMode,
                    startedAt: startedAt,
                    finishedAt: Date(),
                    finalState: .answered,
                    turns: turns,
                    message: plan.spoken
                )
            }

            if plan.type == .clarification {
                turns.append(ComputerUseLoopTurn(
                    index: turnIndex,
                    observation: currentObservation,
                    plan: plan,
                    state: .clarificationNeeded,
                    message: plan.spoken
                ))
                return ComputerUseLoopResponse(
                    ok: false,
                    instruction: request.instruction,
                    accessMode: request.accessMode,
                    startedAt: startedAt,
                    finishedAt: Date(),
                    finalState: .clarificationNeeded,
                    turns: turns,
                    message: plan.spoken
                )
            }

            if plan.type == .unsupported {
                turns.append(ComputerUseLoopTurn(
                    index: turnIndex,
                    observation: currentObservation,
                    plan: plan,
                    state: .unsupported,
                    message: plan.spoken
                ))
                return ComputerUseLoopResponse(
                    ok: false,
                    instruction: request.instruction,
                    accessMode: request.accessMode,
                    startedAt: startedAt,
                    finishedAt: Date(),
                    finalState: .unsupported,
                    turns: turns,
                    message: plan.spoken
                )
            }

            if plan.requiresApproval {
                let message = "Approval is required before PadKey can run this \(plan.risk.rawValue) plan."
                turns.append(ComputerUseLoopTurn(
                    index: turnIndex,
                    observation: currentObservation,
                    plan: plan,
                    state: .approvalRequired,
                    message: message
                ))
                return ComputerUseLoopResponse(
                    ok: false,
                    instruction: request.instruction,
                    accessMode: request.accessMode,
                    startedAt: startedAt,
                    finishedAt: Date(),
                    finalState: .approvalRequired,
                    turns: turns,
                    message: message
                )
            }

            let planIsContextOnly = ComputerUseLoopAnalyzer.isContextOnly(plan)
            let signature = ComputerUseLoopAnalyzer.planSignature(plan)
            if planIsContextOnly && seenContextOnlySignatures.contains(signature) {
                let message = "PadKey re-observed the screen but did not produce an actionable plan."
                turns.append(ComputerUseLoopTurn(
                    index: turnIndex,
                    observation: currentObservation,
                    plan: plan,
                    state: .maxIterationsReached,
                    message: message
                ))
                return ComputerUseLoopResponse(
                    ok: false,
                    instruction: request.instruction,
                    accessMode: request.accessMode,
                    startedAt: startedAt,
                    finishedAt: Date(),
                    finalState: .maxIterationsReached,
                    turns: turns,
                    message: message
                )
            }
            if planIsContextOnly {
                seenContextOnlySignatures.insert(signature)
            }

            let execution = execute(
                plan: plan,
                approvalGranted: false,
                before: currentObservation,
                instruction: request.instruction,
                accessMode: request.accessMode
            )
            currentObservation = execution.afterObservation

            if ComputerUseLoopAnalyzer.executionCompletesUserIntent(execution) {
                turns.append(ComputerUseLoopTurn(
                    index: turnIndex,
                    observation: execution.beforeObservation,
                    plan: plan,
                    execution: execution,
                    state: .succeeded,
                    message: execution.message
                ))
                return ComputerUseLoopResponse(
                    ok: true,
                    instruction: request.instruction,
                    accessMode: request.accessMode,
                    startedAt: startedAt,
                    finishedAt: Date(),
                    finalState: .succeeded,
                    turns: turns,
                    message: execution.message
                )
            }

            if execution.ok && planIsContextOnly {
                turns.append(ComputerUseLoopTurn(
                    index: turnIndex,
                    observation: execution.beforeObservation,
                    plan: plan,
                    execution: execution,
                    state: .needsReplan,
                    message: "Observation refreshed; PadKey still needs an actionable plan."
                ))
                continue
            }

            let state: ComputerUseLoopState = execution.message.lowercased().contains("approval is required")
                ? .approvalRequired
                : .failed
            turns.append(ComputerUseLoopTurn(
                index: turnIndex,
                observation: execution.beforeObservation,
                plan: plan,
                execution: execution,
                state: state,
                message: execution.message
            ))
            return ComputerUseLoopResponse(
                ok: false,
                instruction: request.instruction,
                accessMode: request.accessMode,
                startedAt: startedAt,
                finishedAt: Date(),
                finalState: state,
                turns: turns,
                message: execution.message
            )
        }

        let message = turns.last?.message ?? "PadKey reached the loop limit without completing the instruction."
        return ComputerUseLoopResponse(
            ok: false,
            instruction: request.instruction,
            accessMode: request.accessMode,
            startedAt: startedAt,
            finishedAt: Date(),
            finalState: .maxIterationsReached,
            turns: turns,
            message: message
        )
    }

    private func recoveryActions(
        for failedResult: ComputerUseActionResult,
        originalInstruction: String,
        accessMode: PadKeyAccessModeName,
        approvalGranted: Bool,
        observation: ObservationSnapshot,
        previousResults: [ComputerUseActionResult]
    ) -> [ComputerUseAction]? {
        let failure = VisualPlannerFailureContext(
            failedTool: failedResult.action.tool,
            failedTarget: failedResult.action.target,
            failedValue: failedResult.action.value,
            failedMessage: failedResult.message,
            priorResults: previousResults.suffix(6).map { "\($0.action.tool.rawValue): \($0.state.rawValue) - \($0.message)" }
        )

        if let modelPlan = localVisualModelPlan(
            instruction: originalInstruction,
            accessMode: accessMode,
            observation: observation,
            failure: failure
        ) {
            if modelPlan.requiresApproval && !approvalGranted {
                return nil
            }
            return modelPlan.actions
        }

        let fallback = deterministicRecoveryActions(for: failedResult, observation: observation)
        guard !fallback.isEmpty else { return nil }
        let risk = ProductionSafetyPolicy.risk(for: originalInstruction, actions: fallback)
        if ProductionSafetyPolicy.requiresApproval(mode: accessMode, risk: risk, supportTier: observation.supportTier), !approvalGranted {
            return nil
        }
        return fallback
    }

    private func deterministicRecoveryActions(
        for failedResult: ComputerUseActionResult,
        observation: ObservationSnapshot
    ) -> [ComputerUseAction] {
        switch failedResult.action.tool {
        case .moveResizeWindow, .pressKeyCombo, .pressKey, .typeText:
            return [ComputerUseAction(tool: .wait), failedResult.action]
        case .click, .focusElement, .setElementValue, .activateElement:
            return [ComputerUseAction(tool: .reobserve)]
        default:
            return []
        }
    }

    private func actionSignature(_ action: ComputerUseAction) -> String {
        var parts: [String] = []
        parts.append(action.tool.rawValue)
        parts.append(action.target ?? "")
        parts.append(action.text ?? "")
        parts.append(action.value ?? "")
        parts.append(action.key ?? "")
        parts.append(action.direction ?? "")
        parts.append(action.x.map { String($0) } ?? "")
        parts.append(action.y.map { String($0) } ?? "")
        parts.append(action.endX.map { String($0) } ?? "")
        parts.append(action.endY.map { String($0) } ?? "")
        return parts.joined(separator: "::")
    }

    private func perform(action: ComputerUseAction, observation: ObservationSnapshot) -> ComputerUseActionResult {
        switch action.tool {
        case .openApp, .switchApp:
            return openOrSwitchApplication(action: action)
        case .quitApp:
            return quitApplication(action: action)
        case .wait:
            Thread.sleep(forTimeInterval: 0.35)
            return ComputerUseActionResult(action: action, state: .succeeded, verified: true, message: "Wait completed.")
        case .reobserve:
            return ComputerUseActionResult(action: action, state: .succeeded, verified: true, message: "Observation refreshed.")
        case .pressKey, .pressKeyCombo, .typeText, .scroll:
            guard AXIsProcessTrusted() else {
                return accessibilityBlockedResult(action)
            }
            return performKeyboardOrPointerAction(action)
        case .click:
            guard AXIsProcessTrusted() else {
                return accessibilityBlockedResult(action)
            }
            if action.target?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                return performAccessibilityAction(action, observation: observation)
            }
            return performPointerAction(action)
        case .moveMouse, .doubleClick, .rightClick, .drag:
            guard AXIsProcessTrusted() else {
                return accessibilityBlockedResult(action)
            }
            return performPointerAction(action)
        case .moveResizeWindow:
            guard AXIsProcessTrusted() else {
                return accessibilityBlockedResult(action)
            }
            return tileFrontmostWindow(action: action, observation: observation)
        case .focusElement, .setElementValue, .activateElement:
            guard AXIsProcessTrusted() else {
                return accessibilityBlockedResult(action)
            }
            return performAccessibilityAction(action, observation: observation)
        }
    }

    private func performOCRQuery(_ action: ComputerUseAction) -> ComputerUseActionResult {
        do {
            let lines = try recognizedScreenTextLines()
            let snippet = boundedText(lines.prefix(30).joined(separator: "\n"), limit: 1_200)
            return ComputerUseActionResult(
                action: action,
                state: .succeeded,
                verified: true,
                message: "OCR recognized \(lines.count) line(s):\n\(snippet)"
            )
        } catch ScreenInspectionError.permissionRequired {
            return ComputerUseActionResult(
                action: action,
                state: .blocked,
                verified: false,
                message: ScreenInspectionError.permissionRequired.localizedDescription
            )
        } catch ScreenInspectionError.noTextRecognized {
            return ComputerUseActionResult(
                action: action,
                state: .succeeded,
                verified: true,
                message: "OCR completed, but no readable text was recognized on the current screen."
            )
        } catch {
            return ComputerUseActionResult(
                action: action,
                state: .failed,
                verified: false,
                message: "OCR failed: \(error.localizedDescription)"
            )
        }
    }

    private func performVisibleContentCuration(_ action: ComputerUseAction) -> ComputerUseActionResult {
        do {
            let lines = try recognizedScreenTextLines()
            let context = action.value?.nilIfBlank ?? action.target?.nilIfBlank ?? action.text?.nilIfBlank ?? "visible content"
            let items = curatedVisibleItems(from: lines, context: context)
            guard !items.isEmpty else {
                return ComputerUseActionResult(
                    action: action,
                    state: .failed,
                    verified: false,
                    message: "PadKey read the screen, but did not find enough content-like text to curate."
                )
            }
            let list = items.enumerated()
                .map { "\($0.offset + 1). \($0.element)" }
                .joined(separator: "\n")
            return ComputerUseActionResult(
                action: action,
                state: .succeeded,
                verified: true,
                message: "Curated \(context):\n\(list)"
            )
        } catch ScreenInspectionError.permissionRequired {
            return ComputerUseActionResult(
                action: action,
                state: .blocked,
                verified: false,
                message: ScreenInspectionError.permissionRequired.localizedDescription
            )
        } catch {
            return ComputerUseActionResult(
                action: action,
                state: .failed,
                verified: false,
                message: "Visible-content curation failed: \(error.localizedDescription)"
            )
        }
    }

    private func curatedVisibleItems(from lines: [String], context: String) -> [String] {
        let keywords = curationKeywords(from: context)
        var seen = Set<String>()
        let candidates = lines.compactMap { line -> (String, Int)? in
            let cleaned = cleanRecognizedLine(line)
            let normalized = cleaned.lowercased()
            guard cleaned.count >= 4,
                  cleaned.count <= 180,
                  !seen.contains(normalized),
                  !isLikelyInterfaceChrome(normalized)
            else {
                return nil
            }
            seen.insert(normalized)
            var score = 1
            if cleaned.count >= 18 { score += 1 }
            if cleaned.contains(" ") { score += 1 }
            score += keywords.filter { normalized.contains($0) }.count * 3
            if normalized.contains("pin") || normalized.contains("idea") || normalized.contains("save") {
                score += 1
            }
            return (cleaned, score)
        }

        return candidates
            .sorted { lhs, rhs in
                if lhs.1 == rhs.1 { return lhs.0.count > rhs.0.count }
                return lhs.1 > rhs.1
            }
            .prefix(5)
            .map(\.0)
    }

    private func curationKeywords(from context: String) -> [String] {
        let stopwords: Set<String> = [
            "and", "are", "content", "curate", "curated", "for", "from", "list", "near",
            "pinterest", "results", "the", "then", "this", "visible", "with"
        ]
        let words = context
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count >= 3 && !stopwords.contains($0) }
        return Array(Set(words))
    }

    private func isLikelyInterfaceChrome(_ line: String) -> Bool {
        let exact: Set<String> = [
            "back", "forward", "reload", "share", "extensions", "profile", "tab",
            "new tab", "search", "home", "notifications", "messages", "settings",
            "privacy", "terms", "images", "videos", "shopping", "maps"
        ]
        if exact.contains(line) { return true }
        let patterns = [
            #"^https?://"#,
            #"^[\w.-]+\.(com|net|org|io|app)(/.*)?$"#,
            #"^\d{1,2}:\d{2}"#,
            #"^(file|edit|view|history|bookmarks|window|help)$"#,
            #"^(all|today|following|explore)$"#
        ]
        return patterns.contains { line.range(of: $0, options: .regularExpression) != nil }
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

    private func quitApplication(action: ComputerUseAction) -> ComputerUseActionResult {
        guard let rawName = action.value?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "No application name was provided.")
        }
        guard let resolved = resolveApplication(named: rawName) else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "\(rawName) was not found on this Mac.")
        }
        let runningApps: [NSRunningApplication]
        if let bundleIdentifier = resolved.bundleIdentifier {
            runningApps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier)
        } else if let url = resolved.url {
            runningApps = NSWorkspace.shared.runningApplications.filter { $0.bundleURL == url }
        } else {
            runningApps = []
        }
        guard !runningApps.isEmpty else {
            return ComputerUseActionResult(action: action, state: .succeeded, verified: true, message: "\(resolved.displayName) is not running.")
        }
        runningApps.forEach { _ = $0.terminate() }
        let verified = waitForApplicationTerminated(resolved)
        return ComputerUseActionResult(
            action: action,
            state: verified ? .succeeded : .failed,
            verified: verified,
            message: verified ? "\(resolved.displayName) quit." : "Tried to quit \(resolved.displayName), but verification still sees it running."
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
            if let bundleIdentifier = app.bundleIdentifier,
               NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).contains(where: \.isActive) {
                return true
            }
            if let url = app.url,
               NSWorkspace.shared.runningApplications.contains(where: { $0.bundleURL == url && $0.isActive }) {
                return true
            }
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

    private func waitForApplicationTerminated(_ app: ResolvedApplication) -> Bool {
        for _ in 0..<30 {
            let stillRunning: Bool
            if let bundleIdentifier = app.bundleIdentifier {
                stillRunning = !NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier).isEmpty
            } else if let url = app.url {
                stillRunning = NSWorkspace.shared.runningApplications.contains { $0.bundleURL == url }
            } else {
                stillRunning = false
            }
            if !stillRunning { return true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    private func performKeyboardOrPointerAction(_ action: ComputerUseAction) -> ComputerUseActionResult {
        switch action.tool {
        case .pressKey:
            guard let key = action.key else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing key.")
            }
            return postShortcut(action: action, shortcut: key)
        case .pressKeyCombo:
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

    private func performNewWindow(_ action: ComputerUseAction) -> ComputerUseActionResult {
        if let appName = action.value?.trimmingCharacters(in: .whitespacesAndNewlines), !appName.isEmpty {
            let appResult = openOrSwitchApplication(action: ComputerUseAction(tool: .openApp, value: appName))
            guard appResult.state == .succeeded else {
                return ComputerUseActionResult(action: action, state: appResult.state, verified: false, message: appResult.message)
            }
        }
        let shortcut = postShortcut(action: ComputerUseAction(tool: .pressKeyCombo, key: "command+n"), shortcut: "command+n")
        return ComputerUseActionResult(
            action: action,
            state: shortcut.state,
            verified: shortcut.verified,
            message: shortcut.verified ? "Created a new window." : shortcut.message
        )
    }

    private func openURLInFrontmostBrowser(_ action: ComputerUseAction) -> ComputerUseActionResult {
        guard let rawURL = action.value?.trimmingCharacters(in: .whitespacesAndNewlines), !rawURL.isEmpty else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing URL.")
        }
        let destination = normalizedWebDestination(rawURL)
        let focus = postShortcut(action: ComputerUseAction(tool: .pressKeyCombo, key: "command+l"), shortcut: "command+l")
        guard focus.state == .succeeded else {
            return ComputerUseActionResult(action: action, state: focus.state, verified: false, message: focus.message)
        }
        Thread.sleep(forTimeInterval: 0.12)
        let typed = postText(action: ComputerUseAction(tool: .typeText, text: destination), text: destination)
        guard typed.state == .succeeded else {
            return ComputerUseActionResult(action: action, state: typed.state, verified: false, message: typed.message)
        }
        Thread.sleep(forTimeInterval: 0.08)
        let submitted = postShortcut(action: ComputerUseAction(tool: .pressKey, key: "return"), shortcut: "return")
        return ComputerUseActionResult(
            action: action,
            state: submitted.state,
            verified: submitted.verified,
            message: submitted.verified ? "Submitted \(destination) in the frontmost browser." : submitted.message
        )
    }

    private func normalizedWebDestination(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.contains("://") { return trimmed }
        if trimmed.contains(".") && !trimmed.contains(" ") {
            return "https://\(trimmed)"
        }
        let query = trimmed.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmed
        return "https://www.google.com/search?q=\(query)"
    }

    private func tileFrontmostWindow(action: ComputerUseAction, observation: ObservationSnapshot) -> ComputerUseActionResult {
        guard let placement = action.value?.trimmingCharacters(in: .whitespacesAndNewlines), !placement.isEmpty else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing window placement.")
        }
        guard let pid = observation.processIdentifier else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "No frontmost app is available for tiling.")
        }
        let appElement = AXUIElementCreateApplication(pid)
        guard let window = focusedOrMainWindow(appElement) else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "No frontmost window is available for tiling.")
        }
        guard let frame = frame(forPlacement: placement, near: window) else {
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Unsupported window placement: \(placement).")
        }
        let positioned = setAXPoint(window, attribute: kAXPositionAttribute as String, point: frame.origin)
        let sized = setAXSize(window, attribute: kAXSizeAttribute as String, size: frame.size)
        Thread.sleep(forTimeInterval: 0.12)
        let verified = positioned && sized && windowApproximatelyMatches(window, frame: frame)
        let details = windowFrameDescription(window).map { " Actual: \($0)." } ?? ""
        return ComputerUseActionResult(
            action: action,
            state: verified ? .succeeded : .failed,
            verified: verified,
            message: verified
                ? "Tiled the frontmost window to \(placement)."
                : "Tried to tile the frontmost window to \(placement), but verification failed. positioned=\(positioned) sized=\(sized) target=\(frameDescription(frame)).\(details)"
        )
    }

    private func focusedOrMainWindow(_ appElement: AXUIElement) -> AXUIElement? {
        let focusedAttributes = [kAXFocusedWindowAttribute, kAXMainWindowAttribute].map { $0 as String }
        for attribute in focusedAttributes {
            var value: AnyObject?
            if AXUIElementCopyAttributeValue(appElement, attribute as CFString, &value) == .success,
               let window = value {
                return (window as! AXUIElement)
            }
        }
        var windowsValue: AnyObject?
        if AXUIElementCopyAttributeValue(appElement, kAXWindowsAttribute as CFString, &windowsValue) == .success,
           let windows = windowsValue as? [AXUIElement] {
            return windows.first
        }
        return nil
    }

    private func frame(forPlacement placement: String, near window: AXUIElement?) -> CGRect? {
        PadKeyWindowPlacementPlanner.targetFrame(
            for: placement,
            displays: displaySnapshots(),
            requestedDisplayName: ProcessInfo.processInfo.environment["PADKEY_CONTROL_DISPLAY"]
        )?.cgRect
    }

    private func displaySnapshots() -> [PadKeyDisplaySnapshot] {
        NSScreen.screens.map { screen in
            let normalizedName = normalizeAppName(screen.localizedName)
            return PadKeyDisplaySnapshot(
                name: screen.localizedName,
                frame: PadKeyRect(screen.frame),
                visibleFrame: PadKeyRect(screen.visibleFrame),
                isBuiltIn: normalizedName.contains("built in") || normalizedName.contains("built in retina")
            )
        }
    }

    private func screen(containing window: AXUIElement?) -> NSScreen? {
        guard let window,
              let position = copyCGPoint(window, attribute: kAXPositionAttribute as String),
              let size = copyCGSize(window, attribute: kAXSizeAttribute as String)
        else {
            return nil
        }
        let centerX = position.x + (size.width / 2)
        return NSScreen.screens.first { screen in
            centerX >= screen.frame.minX && centerX <= screen.frame.maxX
        }
    }

    private func setAXPoint(_ element: AXUIElement, attribute: String, point: CGPoint) -> Bool {
        var mutable = point
        guard let value = AXValueCreate(.cgPoint, &mutable) else { return false }
        return AXUIElementSetAttributeValue(element, attribute as CFString, value) == .success
    }

    private func setAXSize(_ element: AXUIElement, attribute: String, size: CGSize) -> Bool {
        var mutable = size
        guard let value = AXValueCreate(.cgSize, &mutable) else { return false }
        return AXUIElementSetAttributeValue(element, attribute as CFString, value) == .success
    }

    private func windowApproximatelyMatches(_ element: AXUIElement, frame: CGRect) -> Bool {
        guard let position = copyCGPoint(element, attribute: kAXPositionAttribute as String),
              let size = copyCGSize(element, attribute: kAXSizeAttribute as String)
        else {
            return false
        }
        let tolerance: CGFloat = 12
        return abs(position.x - frame.origin.x) <= tolerance
            && abs(position.y - frame.origin.y) <= tolerance
            && abs(size.width - frame.size.width) <= tolerance
            && abs(size.height - frame.size.height) <= tolerance
    }

    private func windowFrameDescription(_ element: AXUIElement) -> String? {
        guard let position = copyCGPoint(element, attribute: kAXPositionAttribute as String),
              let size = copyCGSize(element, attribute: kAXSizeAttribute as String)
        else {
            return nil
        }
        return frameDescription(CGRect(origin: position, size: size))
    }

    private func frameDescription(_ frame: CGRect) -> String {
        "x=\(Int(frame.origin.x)) y=\(Int(frame.origin.y)) w=\(Int(frame.size.width)) h=\(Int(frame.size.height))"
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
            if let fallback = performOCRTargetFallback(action: action, target: target) {
                return fallback
            }
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Could not find a visible control matching '\(target)' with Accessibility or OCR.")
        }

        switch action.tool {
        case .click, .activateElement:
            let pressed = AXUIElementPerformAction(element, kAXPressAction as CFString) == .success || clickCenter(of: element)
            return ComputerUseActionResult(
                action: action,
                state: pressed ? .succeeded : .failed,
                verified: pressed,
                message: pressed ? "Activated \(target)." : "Found \(target), but could not activate it."
            )
        case .focusElement:
            let focused = AXUIElementSetAttributeValue(element, kAXFocusedAttribute as CFString, kCFBooleanTrue) == .success
            return ComputerUseActionResult(
                action: action,
                state: focused ? .succeeded : .failed,
                verified: focused,
                message: focused ? "Focused \(target)." : "Found \(target), but could not focus it."
            )
        case .setElementValue:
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

    private func performOCRTargetFallback(action: ComputerUseAction, target: String) -> ComputerUseActionResult? {
        guard [.click, .activateElement, .focusElement, .setElementValue].contains(action.tool) else {
            return nil
        }
        do {
            let observations = try recognizedScreenTextObservations()
            guard let match = ComputerUseVisibleTargetMatcher.bestMatch(for: target, in: observations) else {
                return nil
            }
            let point = screenPoint(forVisionNormalizedBoundingBox: match.observation.normalizedBoundingBox)
            let clicked = postMouseClick(at: point, button: .left, clickCount: 1)
            guard clicked else {
                return ComputerUseActionResult(
                    action: action,
                    state: .failed,
                    verified: false,
                    message: "OCR found '\(match.observation.text)' for '\(target)', but PadKey could not post the pointer click."
                )
            }
            if action.tool == .setElementValue, let value = action.value?.nilIfBlank {
                Thread.sleep(forTimeInterval: 0.12)
                let typed = postText(action: ComputerUseAction(tool: .typeText, text: value), text: value)
                return ComputerUseActionResult(
                    action: action,
                    state: typed.state,
                    verified: typed.verified,
                    message: typed.verified
                        ? "Used OCR fallback to click '\(match.observation.text)' and type the requested value."
                        : "Used OCR fallback to click '\(match.observation.text)', but typing failed: \(typed.message)"
                )
            }
            return ComputerUseActionResult(
                action: action,
                state: .succeeded,
                verified: true,
                message: "Used OCR fallback to activate '\(match.observation.text)' for '\(target)' at \(pointDescription(point))."
            )
        } catch ScreenInspectionError.permissionRequired {
            return ComputerUseActionResult(
                action: action,
                state: .blocked,
                verified: false,
                message: "Accessibility could not find '\(target)', and Screen Recording permission is required for OCR fallback."
            )
        } catch {
            return ComputerUseActionResult(
                action: action,
                state: .failed,
                verified: false,
                message: "Accessibility could not find '\(target)', and OCR fallback failed: \(error.localizedDescription)"
            )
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

    private func performPointerAction(_ action: ComputerUseAction) -> ComputerUseActionResult {
        switch action.tool {
        case .moveMouse:
            guard let point = resolvedPointerPoint(x: action.x, y: action.y) else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing or out-of-bounds pointer coordinates.")
            }
            let posted = postMouseMove(to: point)
            return pointerResult(action: action, posted: posted, message: "Moved pointer to \(pointDescription(point)).")
        case .click:
            guard let point = resolvedPointerPoint(x: action.x, y: action.y) else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing or out-of-bounds click coordinates.")
            }
            let posted = postMouseClick(at: point, button: .left, clickCount: 1)
            return pointerResult(action: action, posted: posted, message: "Clicked \(pointDescription(point)).")
        case .doubleClick:
            guard let point = resolvedPointerPoint(x: action.x, y: action.y) else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing or out-of-bounds double-click coordinates.")
            }
            let posted = postMouseClick(at: point, button: .left, clickCount: 2)
            return pointerResult(action: action, posted: posted, message: "Double-clicked \(pointDescription(point)).")
        case .rightClick:
            guard let point = resolvedPointerPoint(x: action.x, y: action.y) else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing or out-of-bounds right-click coordinates.")
            }
            let posted = postMouseClick(at: point, button: .right, clickCount: 1)
            return pointerResult(action: action, posted: posted, message: "Right-clicked \(pointDescription(point)).")
        case .drag:
            guard let start = resolvedPointerPoint(x: action.x, y: action.y),
                  let end = resolvedPointerPoint(x: action.endX, y: action.endY)
            else {
                return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Missing or out-of-bounds drag coordinates.")
            }
            let posted = postMouseDrag(from: start, to: end)
            return pointerResult(action: action, posted: posted, message: "Dragged from \(pointDescription(start)) to \(pointDescription(end)).")
        default:
            return ComputerUseActionResult(action: action, state: .failed, verified: false, message: "Unsupported pointer action.")
        }
    }

    private func resolvedPointerPoint(x: Double?, y: Double?) -> CGPoint? {
        guard let x, let y, x.isFinite, y.isFinite, x >= 0, y >= 0 else { return nil }
        let frame = CGDisplayBounds(CGMainDisplayID())
        if x <= 1, y <= 1 {
            return CGPoint(x: frame.minX + CGFloat(x) * frame.width, y: frame.minY + CGFloat(y) * frame.height)
        }
        let point = CGPoint(x: x, y: y)
        return frame.contains(point) ? point : nil
    }

    private func screenPoint(forVisionNormalizedBoundingBox box: PadKeyRect) -> CGPoint {
        let frame = CGDisplayBounds(CGMainDisplayID())
        let centerX = box.x + box.width / 2
        let centerYFromBottom = box.y + box.height / 2
        return CGPoint(
            x: frame.minX + CGFloat(centerX) * frame.width,
            y: frame.minY + CGFloat(1 - centerYFromBottom) * frame.height
        )
    }

    private func pointerResult(action: ComputerUseAction, posted: Bool, message: String) -> ComputerUseActionResult {
        ComputerUseActionResult(
            action: action,
            state: posted ? .succeeded : .failed,
            verified: posted,
            message: posted ? message : "Could not post the pointer event."
        )
    }

    private func postMouseMove(to point: CGPoint) -> Bool {
        guard let event = CGEvent(
            mouseEventSource: nil,
            mouseType: .mouseMoved,
            mouseCursorPosition: point,
            mouseButton: .left
        ) else {
            return false
        }
        event.post(tap: .cghidEventTap)
        return true
    }

    private func postMouseClick(at point: CGPoint, button: CGMouseButton, clickCount: Int) -> Bool {
        let downType: CGEventType = button == .right ? .rightMouseDown : .leftMouseDown
        let upType: CGEventType = button == .right ? .rightMouseUp : .leftMouseUp
        let boundedClickCount = max(1, min(clickCount, 2))
        for index in 1...boundedClickCount {
            guard let down = CGEvent(mouseEventSource: nil, mouseType: downType, mouseCursorPosition: point, mouseButton: button),
                  let up = CGEvent(mouseEventSource: nil, mouseType: upType, mouseCursorPosition: point, mouseButton: button)
            else {
                return false
            }
            let clickState = Int64(boundedClickCount == 2 ? index : 1)
            down.setIntegerValueField(.mouseEventClickState, value: clickState)
            up.setIntegerValueField(.mouseEventClickState, value: clickState)
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            Thread.sleep(forTimeInterval: 0.04)
        }
        return true
    }

    private func postMouseDrag(from start: CGPoint, to end: CGPoint) -> Bool {
        guard postMouseMove(to: start),
              let down = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDown, mouseCursorPosition: start, mouseButton: .left),
              let drag = CGEvent(mouseEventSource: nil, mouseType: .leftMouseDragged, mouseCursorPosition: end, mouseButton: .left),
              let up = CGEvent(mouseEventSource: nil, mouseType: .leftMouseUp, mouseCursorPosition: end, mouseButton: .left)
        else {
            return false
        }
        down.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.05)
        drag.post(tap: .cghidEventTap)
        Thread.sleep(forTimeInterval: 0.05)
        up.post(tap: .cghidEventTap)
        return true
    }

    private func pointDescription(_ point: CGPoint) -> String {
        "x=\(Int(point.x)) y=\(Int(point.y))"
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

    private func accessibilityTreeSummary(pid: pid_t, limit: Int) -> [String] {
        guard AXIsProcessTrusted() else { return ["Accessibility permission is not granted."] }
        let appElement = AXUIElementCreateApplication(pid)
        var lines: [String] = []
        appendAccessibilitySummary(element: appElement, depth: 0, limit: limit, lines: &lines)
        return lines.isEmpty ? ["No Accessibility elements were available."] : lines
    }

    private func focusedWindowAccessibilityTree(pid: pid_t, limit: Int) -> [String] {
        guard AXIsProcessTrusted() else { return ["Accessibility permission is not granted."] }
        let appElement = AXUIElementCreateApplication(pid)
        guard let window = focusedOrMainWindow(appElement) else {
            return accessibilityTreeSummary(pid: pid, limit: limit)
        }
        var lines: [String] = []
        appendAccessibilitySummary(element: window, depth: 0, limit: limit, lines: &lines)
        return lines.isEmpty ? ["No focused window Accessibility elements were available."] : lines
    }

    private func appendAccessibilitySummary(
        element: AXUIElement,
        depth: Int,
        limit: Int,
        lines: inout [String]
    ) {
        guard depth < 6, lines.count < limit else { return }
        let summary = summarizedAttributes(element)
        if !summary.isEmpty {
            let indent = String(repeating: "  ", count: depth)
            lines.append("\(indent)- \(summary)")
        }
        var children: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &children) == .success,
              let childArray = children as? [AXUIElement]
        else {
            return
        }
        for child in childArray {
            guard lines.count < limit else { return }
            appendAccessibilitySummary(element: child, depth: depth + 1, limit: limit, lines: &lines)
        }
    }

    private func summarizedAttributes(_ element: AXUIElement) -> String {
        let attributes = [
            ("role", kAXRoleAttribute as String),
            ("title", kAXTitleAttribute as String),
            ("description", kAXDescriptionAttribute as String),
            ("value", kAXValueAttribute as String),
            ("identifier", "AXIdentifier")
        ]
        let values = attributes.compactMap { label, attribute -> String? in
            var value: AnyObject?
            guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success,
                  let text = value as? String,
                  let normalized = text.nilIfBlank
            else {
                return nil
            }
            return "\(label)=\(normalized)"
        }
        return values.joined(separator: " ")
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

private extension String {
    var nilIfBlank: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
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
