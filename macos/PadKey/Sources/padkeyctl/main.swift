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
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 20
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

    private func request(method: String, path: String, body: Data? = nil) throws -> String {
        var request = URLRequest(url: baseURL.appendingPathComponent(path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = body

        let semaphore = DispatchSemaphore(value: 0)
        var output: Result<String, Error> = .failure(CLIError.badResponse("No response."))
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
            output = .success(text)
        }.resume()
        semaphore.wait()
        return try output.get()
    }
}

do {
    try PadKeyCtl().run(arguments: Array(CommandLine.arguments.dropFirst()))
} catch {
    FileHandle.standardError.write(Data("\(error.localizedDescription)\n".utf8))
    exit(error is CLIError ? 2 : 1)
}
