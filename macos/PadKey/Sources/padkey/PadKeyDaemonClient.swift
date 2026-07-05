import Foundation
import PadKeyDaemonCore

enum PadKeyDaemonClientError: LocalizedError {
    case emptyInstruction
    case unavailable(String)
    case badStatus(Int, String)
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case .emptyInstruction:
            return "Tell me what you want PadKey to do."
        case .unavailable(let message):
            return "padkeyd is unavailable: \(message)"
        case .badStatus(let status, let body):
            return "padkeyd returned HTTP \(status): \(body)"
        case .badResponse(let message):
            return message
        }
    }
}

struct PadKeyDaemonApprovalRequest {
    let execute: (@escaping (MacCommandResponse) -> Void) -> Void
}

struct PadKeyDaemonCommandResult {
    let response: MacCommandResponse
    let approvalRequest: PadKeyDaemonApprovalRequest?
    let shouldFallbackToLegacy: Bool
}

final class PadKeyDaemonClient {
    static let shared = PadKeyDaemonClient()

    private let baseURL: URL
    private let session: URLSession
    private let decoder = JSONDecoder()
    private let encoder = JSONEncoder()

    init(port: UInt16 = DaemonDefaults.defaultPort) {
        baseURL = URL(string: "http://127.0.0.1:\(port)")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 45
        configuration.timeoutIntervalForResource = 70
        session = URLSession(configuration: configuration)
        decoder.dateDecodingStrategy = .iso8601
        encoder.dateEncodingStrategy = .iso8601
    }

    func runLoop(
        instruction: String,
        accessMode: PadKeyAccessMode,
        completion: @escaping (Result<PadKeyDaemonCommandResult, Error>) -> Void
    ) {
        let cleaned = instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            completion(.failure(PadKeyDaemonClientError.emptyInstruction))
            return
        }

        let request = ComputerUsePlanRequest(instruction: cleaned, accessMode: accessMode.daemonName)
        post(path: "/loop/audit", body: request) { [weak self] (result: Result<ComputerUseAuditedLoopResponse, Error>) in
            guard let self else { return }
            switch result {
            case .failure(let error):
                completion(.failure(error))
            case .success(let audited):
                let approval = self.approvalRequestIfNeeded(
                    audited: audited,
                    instruction: cleaned,
                    accessMode: accessMode
                )
                completion(.success(PadKeyDaemonCommandMapper.commandResult(from: audited, approval: approval)))
            }
        }
    }

    private func approvalRequestIfNeeded(
        audited: ComputerUseAuditedLoopResponse,
        instruction: String,
        accessMode: PadKeyAccessMode
    ) -> PadKeyDaemonApprovalRequest? {
        guard audited.loop.finalState == .approvalRequired,
              let plan = audited.loop.turns.last?.plan
        else {
            return nil
        }

        return PadKeyDaemonApprovalRequest { [weak self] completion in
            guard let self else {
                completion(.failure(intent: "daemon_approval", spoken: "padkeyd is unavailable."))
                return
            }
            let request = ComputerUseExecutionRequest(plan: plan, approvalGranted: true)
            self.post(path: "/execute", body: request) { (result: Result<ComputerUseExecutionResponse, Error>) in
                switch result {
                case .failure(let error):
                    completion(.failure(
                        intent: "daemon_approval",
                        spoken: error.localizedDescription,
                        frontmostApp: plan.supportTier.rawValue,
                        message: "The approved daemon action did not complete."
                    ))
                case .success(let response):
                    completion(PadKeyDaemonCommandMapper.response(
                        from: response,
                        instruction: instruction,
                        accessMode: accessMode
                    ))
                }
            }
        }
    }

    private func post<RequestBody: Encodable, ResponseBody: Decodable>(
        path: String,
        body: RequestBody,
        completion: @escaping (Result<ResponseBody, Error>) -> Void
    ) {
        let url = baseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            request.httpBody = try encoder.encode(body)
        } catch {
            completion(.failure(error))
            return
        }

        session.dataTask(with: request) { [decoder] data, response, error in
            if let error {
                completion(.failure(PadKeyDaemonClientError.unavailable(error.localizedDescription)))
                return
            }
            guard let http = response as? HTTPURLResponse else {
                completion(.failure(PadKeyDaemonClientError.badResponse("padkeyd did not return an HTTP response.")))
                return
            }
            let bodyText = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            guard (200..<300).contains(http.statusCode) else {
                completion(.failure(PadKeyDaemonClientError.badStatus(http.statusCode, bodyText)))
                return
            }
            guard let data else {
                completion(.failure(PadKeyDaemonClientError.badResponse("padkeyd returned an empty response.")))
                return
            }
            do {
                completion(.success(try decoder.decode(ResponseBody.self, from: data)))
            } catch {
                completion(.failure(PadKeyDaemonClientError.badResponse(error.localizedDescription)))
            }
        }.resume()
    }
}

enum PadKeyDaemonCommandMapper {
    static func commandResult(
        from audited: ComputerUseAuditedLoopResponse,
        approval: PadKeyDaemonApprovalRequest?
    ) -> PadKeyDaemonCommandResult {
        let response = response(from: audited, confirmationId: nil)
        return PadKeyDaemonCommandResult(
            response: response,
            approvalRequest: approval,
            shouldFallbackToLegacy: shouldFallbackToLegacy(audited)
        )
    }

    static func response(
        from audited: ComputerUseAuditedLoopResponse,
        confirmationId: String?
    ) -> MacCommandResponse {
        let loop = audited.loop
        let report = audited.report
        let lastTurn = loop.turns.last
        let plan = lastTurn?.plan
        let frontmostApp = lastTurn?.execution?.afterObservation.frontmostAppName
            ?? lastTurn?.observation.frontmostAppName
        let actions = loop.turns.flatMap { turn in
            turn.plan.actions.map { actionRecord(from: $0, appName: turn.observation.frontmostAppName) }
        }
        let selectedTarget = actions.last?.target
            ?? plan?.actions.compactMap(\.target).last
            ?? plan?.visualContract?.steps.last?.targetDescription
        let clarification = clarificationText(for: loop.finalState, message: loop.message, plan: plan, report: report)

        return MacCommandResponse(
            ok: loop.ok,
            intent: "daemon_\(loop.finalState.rawValue)",
            spoken: spokenText(for: loop, plan: plan, report: report),
            actions: actions,
            frontmostApp: frontmostApp,
            selectedTarget: selectedTarget,
            actionResult: actionResult(for: loop, report: report),
            clarification: clarification,
            options: plan?.options.isEmpty == false ? plan?.options : nil,
            confirmationRequired: loop.finalState == .approvalRequired,
            confirmationId: confirmationId,
            permissionRequired: permissionRequirement(from: report),
            message: messageText(for: report)
        )
    }

    static func response(
        from execution: ComputerUseExecutionResponse,
        instruction: String,
        accessMode: PadKeyAccessMode
    ) -> MacCommandResponse {
        let records = execution.results.map { result in
            actionRecord(from: result.action, appName: execution.afterObservation.frontmostAppName)
        }
        let failed = execution.results.first { !$0.verified || $0.state != .succeeded }
        let spoken = execution.ok
            ? execution.message
            : failed?.message ?? execution.message
        return MacCommandResponse(
            ok: execution.ok,
            intent: execution.ok ? "daemon_approved_action" : "daemon_approved_action_failed",
            spoken: spoken,
            actions: records,
            frontmostApp: execution.afterObservation.frontmostAppName,
            selectedTarget: records.last?.target,
            actionResult: execution.message,
            clarification: execution.ok ? nil : failed?.message,
            options: nil,
            confirmationRequired: false,
            confirmationId: nil,
            permissionRequired: execution.message.localizedCaseInsensitiveContains("permission") ? "Accessibility or Screen Recording" : nil,
            message: "Approved via padkeyd in \(accessMode.title) mode for: \(instruction)"
        )
    }

    static func withConfirmation(_ response: MacCommandResponse, confirmationId: String) -> MacCommandResponse {
        MacCommandResponse(
            ok: response.ok,
            intent: response.intent,
            spoken: response.spoken,
            actions: response.actions,
            frontmostApp: response.frontmostApp,
            selectedTarget: response.selectedTarget,
            actionResult: response.actionResult,
            clarification: response.clarification,
            options: response.options,
            confirmationRequired: true,
            confirmationId: confirmationId,
            permissionRequired: response.permissionRequired,
            message: response.message
        )
    }

    private static func shouldFallbackToLegacy(_ audited: ComputerUseAuditedLoopResponse) -> Bool {
        guard !audited.loop.ok else { return false }
        return audited.report.failureKinds.contains(.modelUnavailable)
            || audited.report.failureKinds.contains(.plannerExhausted)
            || audited.loop.finalState == .failed
            || audited.loop.finalState == .maxIterationsReached
    }

    private static func spokenText(
        for loop: ComputerUseLoopResponse,
        plan: ComputerUsePlan?,
        report: ComputerUseCompletionReport
    ) -> String {
        switch loop.finalState {
        case .approvalRequired:
            return "I need approval before I do that. \(plan?.spoken ?? loop.message)"
        case .clarificationNeeded:
            return plan?.spoken ?? loop.message
        case .unsupported:
            return plan?.spoken ?? report.nextStep
        default:
            return loop.message.isEmpty ? (plan?.spoken ?? report.nextStep) : loop.message
        }
    }

    private static func actionResult(
        for loop: ComputerUseLoopResponse,
        report: ComputerUseCompletionReport
    ) -> String {
        let failures = report.failureKinds
            .filter { $0 != .none }
            .map(\.rawValue)
            .joined(separator: ", ")
        let suffix = failures.isEmpty ? "" : " Failure: \(failures)."
        return "padkeyd loop \(loop.finalState.rawValue) after \(loop.turns.count) turn\(loop.turns.count == 1 ? "" : "s").\(suffix)"
    }

    private static func clarificationText(
        for state: ComputerUseLoopState,
        message: String,
        plan: ComputerUsePlan?,
        report: ComputerUseCompletionReport
    ) -> String? {
        switch state {
        case .clarificationNeeded:
            return plan?.spoken ?? message
        case .unsupported, .failed, .maxIterationsReached:
            return report.nextStep
        case .approvalRequired:
            return "Confirm if you want PadKey to continue."
        default:
            return nil
        }
    }

    private static func permissionRequirement(from report: ComputerUseCompletionReport) -> String? {
        if report.failureKinds.contains(.permissionMissing) {
            return "Accessibility or Screen Recording"
        }
        return nil
    }

    private static func messageText(for report: ComputerUseCompletionReport) -> String? {
        let failures = report.failureKinds
            .filter { $0 != .none }
            .map(\.rawValue)
            .joined(separator: ", ")
        return failures.isEmpty ? report.nextStep : "\(report.nextStep) [\(failures)]"
    }

    private static func actionRecord(from action: ComputerUseAction, appName: String?) -> MacCommandActionRecord {
        MacCommandActionRecord(
            type: action.tool.rawValue,
            appName: appName,
            nodeId: nil,
            target: action.target ?? action.value ?? coordinateTarget(from: action) ?? action.key ?? action.direction,
            text: action.text ?? action.value
        )
    }

    private static func coordinateTarget(from action: ComputerUseAction) -> String? {
        guard let x = action.x, let y = action.y else { return nil }
        if let endX = action.endX, let endY = action.endY {
            return "\(x),\(y) -> \(endX),\(endY)"
        }
        return "\(x),\(y)"
    }
}

extension PadKeyAccessMode {
    var daemonName: PadKeyAccessModeName {
        switch self {
        case .askForApproval:
            return .askForApproval
        case .approveForMe:
            return .approveForMe
        case .fullAccess:
            return .fullAccess
        }
    }
}
