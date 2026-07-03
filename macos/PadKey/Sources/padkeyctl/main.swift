import Foundation
import PadKeyDaemonCore

private enum CLIError: LocalizedError {
    case usage
    case daemonUnavailable(String)
    case badResponse(String)

    var errorDescription: String? {
        switch self {
        case .usage:
            return """
            usage:
              padkeyctl status
              padkeyctl diagnose
              padkeyctl observe
              padkeyctl eval
              padkeyctl request-accessibility
              padkeyctl plan [--ask|--approve|--full] <instruction>
              padkeyctl run [--ask|--approve|--full] <instruction>
              padkeyctl inject [--ask|--approve|--full] <instruction>
              padkeyctl eval-run [--live] [--include-disruptive] [--ask|--approve|--full]
            """
        case .daemonUnavailable(let message):
            return "padkeyd is unavailable: \(message)"
        case .badResponse(let message):
            return message
        }
    }
}

private final class PadKeyCtl {
    private let baseURL: URL
    private let session: URLSession

    init() {
        let port = ProcessInfo.processInfo.environment["PADKEYD_PORT"] ?? "\(DaemonDefaults.defaultPort)"
        baseURL = URL(string: "http://127.0.0.1:\(port)")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 90
        session = URLSession(configuration: configuration)
    }

    func run(arguments: [String]) throws {
        guard let command = arguments.first else { throw CLIError.usage }
        switch command {
        case "status":
            print(try request(method: "GET", path: "/status"))
        case "diagnose":
            print(try request(method: "GET", path: "/diagnose"))
        case "observe":
            print(try request(method: "GET", path: "/observe"))
        case "eval":
            print(try request(method: "GET", path: "/eval/manifest"))
        case "request-accessibility":
            print(try request(method: "POST", path: "/permissions/accessibility/request"))
        case "plan":
            try plan(arguments: Array(arguments.dropFirst()))
        case "run":
            try runInstruction(arguments: Array(arguments.dropFirst()))
        case "inject":
            try runInstruction(arguments: Array(arguments.dropFirst()))
        case "eval-run":
            try runProbeSuite(arguments: Array(arguments.dropFirst()))
        case "help", "--help", "-h":
            throw CLIError.usage
        default:
            throw CLIError.usage
        }
    }

    private func plan(arguments: [String]) throws {
        var mode: PadKeyAccessModeName = .approveForMe
        var words: [String] = []
        for argument in arguments {
            switch argument {
            case "--ask":
                mode = .askForApproval
            case "--approve":
                mode = .approveForMe
            case "--full":
                mode = .fullAccess
            default:
                words.append(argument)
            }
        }
        let instruction = words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else { throw CLIError.usage }
        let body = try JSONEncoder().encode(ComputerUsePlanRequest(instruction: instruction, accessMode: mode))
        print(try request(method: "POST", path: "/plan", body: body))
    }

    private func runInstruction(arguments: [String]) throws {
        var mode: PadKeyAccessModeName = .approveForMe
        var words: [String] = []
        for argument in arguments {
            switch argument {
            case "--ask":
                mode = .askForApproval
            case "--approve":
                mode = .approveForMe
            case "--full":
                mode = .fullAccess
            default:
                words.append(argument)
            }
        }
        let instruction = words.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else { throw CLIError.usage }
        let body = try JSONEncoder().encode(ComputerUsePlanRequest(instruction: instruction, accessMode: mode))
        print(try request(method: "POST", path: "/run", body: body))
    }

    private func runProbeSuite(arguments: [String]) throws {
        var mode: PadKeyAccessModeName = .approveForMe
        var live = false
        var includeDisruptive = false
        for argument in arguments {
            switch argument {
            case "--ask":
                mode = .askForApproval
            case "--approve":
                mode = .approveForMe
            case "--full":
                mode = .fullAccess
            case "--live":
                live = true
            case "--include-disruptive":
                includeDisruptive = true
            default:
                throw CLIError.usage
            }
        }

        let results = builtinProbeCases.map { probe in
            if live, probe.isDisruptive, !includeDisruptive {
                return skippedProbe(probe, live: live)
            }
            return runProbe(probe, mode: mode, live: live)
        }
        let report = ProbeReport(
            generatedAt: Date(),
            accessMode: mode,
            live: live,
            includeDisruptive: includeDisruptive,
            passed: results.filter { $0.ok && !$0.skipped }.count,
            failed: results.filter { !$0.ok }.count,
            skipped: results.filter(\.skipped).count,
            knownGaps: results.filter(\.knownGap).count,
            results: results
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(report)
        print(String(data: data, encoding: .utf8) ?? "{}")
    }

    private func skippedProbe(_ probe: ProbeCase, live: Bool) -> ProbeResult {
        ProbeResult(
            id: probe.id,
            instruction: probe.instruction,
            live: live,
            skipped: true,
            ok: true,
            knownGap: probe.knownGapDescription != nil,
            message: "Skipped by default because this live probe can change apps, windows, files, or visible UI. Re-run with --include-disruptive to execute it.",
            assertionFailures: probe.knownGapDescription.map { [$0] } ?? [],
            planType: nil,
            actionTools: [],
            risk: nil,
            requiresApproval: nil
        )
    }

    private func runProbe(_ probe: ProbeCase, mode: PadKeyAccessModeName, live: Bool) -> ProbeResult {
        do {
            let body = try JSONEncoder().encode(ComputerUsePlanRequest(instruction: probe.instruction, accessMode: mode))
            let path = live ? "/run" : "/plan"
            let data = try requestData(method: "POST", path: path, body: body)
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if live {
                let response = try decoder.decode(ComputerUseExecutionResponse.self, from: data)
                let assertionFailures = planAssertionFailures(for: probe, plan: response.plan)
                return ProbeResult(
                    id: probe.id,
                    instruction: probe.instruction,
                    live: live,
                    skipped: false,
                    ok: response.ok && assertionFailures.isEmpty,
                    knownGap: probe.knownGapDescription != nil,
                    message: assertionFailures.isEmpty ? response.message : "Plan contract failed: \(assertionFailures.joined(separator: "; "))",
                    assertionFailures: assertionFailures,
                    planType: response.plan.type,
                    actionTools: response.plan.actions.map(\.tool),
                    risk: response.plan.risk,
                    requiresApproval: response.plan.requiresApproval
                )
            } else {
                let plan = try decoder.decode(ComputerUsePlan.self, from: data)
                let assertionFailures = planAssertionFailures(for: probe, plan: plan)
                return ProbeResult(
                    id: probe.id,
                    instruction: probe.instruction,
                    live: live,
                    skipped: false,
                    ok: assertionFailures.isEmpty,
                    knownGap: probe.knownGapDescription != nil,
                    message: assertionFailures.isEmpty ? "Plan matched expected contract." : "Plan contract failed: \(assertionFailures.joined(separator: "; "))",
                    assertionFailures: assertionFailures,
                    planType: plan.type,
                    actionTools: plan.actions.map(\.tool),
                    risk: plan.risk,
                    requiresApproval: plan.requiresApproval
                )
            }
        } catch {
            return ProbeResult(
                id: probe.id,
                instruction: probe.instruction,
                live: live,
                skipped: false,
                ok: false,
                knownGap: probe.knownGapDescription != nil,
                message: error.localizedDescription,
                assertionFailures: [error.localizedDescription],
                planType: nil,
                actionTools: [],
                risk: nil,
                requiresApproval: nil
            )
        }
    }

    private func planAssertionFailures(for probe: ProbeCase, plan: ComputerUsePlan) -> [String] {
        var failures: [String] = []
        if let expected = probe.expectedPlanType, plan.type != expected {
            failures.append("expected planType \(expected.rawValue), got \(plan.type.rawValue)")
        }
        if let expected = probe.expectedActionTools {
            let actual = plan.actions.map(\.tool)
            if actual != expected {
                failures.append("expected tools \(expected.map(\.rawValue)), got \(actual.map(\.rawValue))")
            }
        }
        if let expected = probe.expectedRisk, plan.risk != expected {
            failures.append("expected risk \(expected.rawValue), got \(plan.risk.rawValue)")
        }
        if let expected = probe.expectedRequiresApproval, plan.requiresApproval != expected {
            failures.append("expected requiresApproval \(expected), got \(plan.requiresApproval)")
        }
        let searchableValues = plan.actions.flatMap { action in
            [action.target, action.text, action.value, action.key, action.direction].compactMap { $0 }
        }.joined(separator: " ").lowercased()
        for fragment in probe.expectedValueFragments {
            if !searchableValues.contains(fragment.lowercased()) {
                failures.append("missing value fragment '\(fragment)'")
            }
        }
        return failures
    }

    private func request(method: String, path: String, body: Data? = nil) throws -> String {
        let data = try requestData(method: method, path: path, body: body)
        return String(data: data, encoding: .utf8) ?? ""
    }

    private func requestData(method: String, path: String, body: Data? = nil) throws -> Data {
        var request = URLRequest(url: baseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let semaphore = DispatchSemaphore(value: 0)
        var output: Result<Data, Error> = .failure(CLIError.badResponse("No response."))
        session.dataTask(with: request) { data, response, error in
            defer { semaphore.signal() }
            if let error {
                output = .failure(CLIError.daemonUnavailable(error.localizedDescription))
                return
            }
            guard let http = response as? HTTPURLResponse, let data else {
                output = .failure(CLIError.badResponse("padkeyd returned no HTTP response."))
                return
            }
            let text = String(data: data, encoding: .utf8) ?? ""
            guard (200..<300).contains(http.statusCode) else {
                output = .failure(CLIError.badResponse(text.isEmpty ? "padkeyd returned HTTP \(http.statusCode)." : text))
                return
            }
            output = .success(data)
        }.resume()
        semaphore.wait()
        return try output.get()
    }
}

private struct ProbeCase {
    var id: String
    var instruction: String
    var isDisruptive: Bool = true
    var expectedPlanType: ComputerUsePlanType? = nil
    var expectedActionTools: [ComputerUseActionTool]? = nil
    var expectedRisk: ComputerUseRisk? = nil
    var expectedRequiresApproval: Bool? = nil
    var expectedValueFragments: [String] = []
    var knownGapDescription: String? = nil
}

private struct ProbeReport: Codable {
    var generatedAt: Date
    var accessMode: PadKeyAccessModeName
    var live: Bool
    var includeDisruptive: Bool
    var passed: Int
    var failed: Int
    var skipped: Int
    var knownGaps: Int
    var results: [ProbeResult]
}

private struct ProbeResult: Codable {
    var id: String
    var instruction: String
    var live: Bool
    var skipped: Bool
    var ok: Bool
    var knownGap: Bool
    var message: String
    var assertionFailures: [String]
    var planType: ComputerUsePlanType?
    var actionTools: [ComputerUseActionTool]
    var risk: ComputerUseRisk?
    var requiresApproval: Bool?
}

private let builtinProbeCases: [ProbeCase] = [
    .init(
        id: "hello",
        instruction: "hello",
        isDisruptive: false,
        expectedPlanType: .answer,
        expectedActionTools: [],
        expectedRisk: .readOnly
    ),
    .init(
        id: "screen-query",
        instruction: "what app am I in",
        isDisruptive: false,
        expectedPlanType: .actionPlan,
        expectedActionTools: [.screenshot, .ocrQuery],
        expectedRisk: .readOnly
    ),
    .init(
        id: "open-safari",
        instruction: "open Safari",
        expectedPlanType: .actionPlan,
        expectedActionTools: [.openApp],
        expectedRisk: .reversible,
        expectedValueFragments: ["Safari"]
    ),
    .init(
        id: "polite-open-safari",
        instruction: "could you please open Safari",
        expectedPlanType: .actionPlan,
        expectedActionTools: [.openApp],
        expectedRisk: .reversible,
        expectedValueFragments: ["Safari"]
    ),
    .init(
        id: "new-note",
        instruction: "make a new note",
        expectedPlanType: .multiStepPlan,
        expectedActionTools: [.openApp, .shortcut],
        expectedRisk: .reversible,
        expectedValueFragments: ["notes", "command+n"]
    ),
    .init(
        id: "filler-new-note",
        instruction: "um I would like you to make a new note",
        expectedPlanType: .multiStepPlan,
        expectedActionTools: [.openApp, .shortcut],
        expectedRisk: .reversible,
        expectedValueFragments: ["notes", "command+n"]
    ),
    .init(
        id: "codex-new-chat",
        instruction: "new chat in this app",
        expectedPlanType: .actionPlan,
        expectedActionTools: [.click],
        expectedRisk: .reversible,
        expectedValueFragments: ["New Chat"]
    ),
    .init(
        id: "chrome-two-window-workspace",
        instruction: "open two windows of Chrome, put one window on the left side and the other on the right side, open YouTube on the left, and search Google for grocery stores near me on the right",
        expectedPlanType: .multiStepPlan,
        expectedActionTools: [.openApp, .newWindow, .wait, .tileWindow, .openURL, .newWindow, .wait, .tileWindow, .openURL],
        expectedRisk: .internet,
        expectedValueFragments: ["chrome", "leftHalf", "https://www.youtube.com", "rightHalf", "grocery%20stores%20near%20me"]
    ),
    .init(
        id: "chrome-pinterest-google-workspace",
        instruction: "open two windows of Chrome, put one window on the left and the other on the right, go to Pinterest on the left and search for kitchen ideas, then search Google for grocery stores near me on the right",
        expectedPlanType: .multiStepPlan,
        expectedActionTools: [.openApp, .newWindow, .wait, .tileWindow, .openURL, .newWindow, .wait, .tileWindow, .openURL],
        expectedRisk: .internet,
        expectedValueFragments: ["chrome", "leftHalf", "pinterest.com", "kitchen%20ideas", "rightHalf", "grocery%20stores%20near%20me"]
    ),
    .init(
        id: "chrome-pinterest-curation-workflow",
        instruction: "open two windows of Chrome, put one on the left and one on the right, go to Pinterest on the left and search for kitchen ideas, search Google for grocery stores near me on the right, then curate a list from the Pinterest results",
        expectedPlanType: .multiStepPlan,
        expectedActionTools: [.openApp, .newWindow, .wait, .tileWindow, .openURL, .newWindow, .wait, .tileWindow, .openURL, .wait, .screenshot, .ocrQuery, .curateVisibleContent],
        expectedRisk: .internet,
        expectedValueFragments: ["chrome", "leftHalf", "pinterest.com", "kitchen%20ideas", "rightHalf", "grocery%20stores%20near%20me", "Pinterest results for kitchen ideas"]
    ),
    .init(
        id: "polite-chrome-workspace",
        instruction: "um could you please open two windows of Chrome, put one on the left and one on the right, open YouTube on the left, and search Google for grocery stores near me on the right",
        expectedPlanType: .multiStepPlan,
        expectedActionTools: [.openApp, .newWindow, .wait, .tileWindow, .openURL, .newWindow, .wait, .tileWindow, .openURL],
        expectedRisk: .internet,
        expectedValueFragments: ["chrome", "leftHalf", "https://www.youtube.com", "rightHalf", "grocery%20stores%20near%20me"]
    ),
    .init(
        id: "chrome-side-by-side-speech-variant",
        instruction: "um open up two Chrome windows side by side, make them equal halves, put YouTube on the left and Google grocery stores near me on the right",
        expectedPlanType: .multiStepPlan,
        expectedActionTools: [.openApp, .newWindow, .wait, .tileWindow, .openURL, .newWindow, .wait, .tileWindow, .openURL],
        expectedRisk: .internet,
        expectedValueFragments: ["chrome", "leftHalf", "https://www.youtube.com", "rightHalf", "grocery%20stores%20near%20me"]
    ),
    .init(
        id: "chrome-split-pinterest-list-variant",
        instruction: "split Chrome into left and right halves, go to Pinterest.com for kitchen storage ideas on the left, and on the right search nearby grocery stores, then pull together a list from Pinterest",
        expectedPlanType: .multiStepPlan,
        expectedActionTools: [.openApp, .newWindow, .wait, .tileWindow, .openURL, .newWindow, .wait, .tileWindow, .openURL, .wait, .screenshot, .ocrQuery, .curateVisibleContent],
        expectedRisk: .internet,
        expectedValueFragments: ["chrome", "leftHalf", "pinterest.com", "kitchen%20storage%20ideas", "rightHalf", "nearby%20grocery%20stores", "Pinterest results for kitchen storage ideas"]
    ),
    .init(
        id: "invisible-control",
        instruction: "click the invisible button",
        expectedPlanType: .actionPlan,
        expectedActionTools: [.click],
        expectedRisk: .reversible,
        expectedValueFragments: ["invisible button"]
    )
]

do {
    try PadKeyCtl().run(arguments: Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(error is CLIError ? 2 : 1)
}
