import Foundation

final class PolishService {
    init() {}

    func polish(_ text: String, transform: TransformEntry? = nil, completion: @escaping (Result<String, Error>) -> Void) {
        polishDetailed(text, transform: transform, context: .unknown) { result in
            completion(result.map(\.text))
        }
    }

    func polishDetailed(
        _ text: String,
        transform: TransformEntry? = nil,
        context: PolishContext = .unknown,
        completion: @escaping (Result<PolishResult, Error>) -> Void
    ) {
        let startedAt = Date()
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else {
            completion(.failure(PolishError.emptyInput))
            return
        }

        completion(.success(PolishResult(
            text: Self.localPolish(input),
            usedAI: false,
            provider: "Local cleanup",
            duration: Date().timeIntervalSince(startedAt),
            fallbackReason: nil
        )))
    }

    private static func localPolish(_ input: String) -> String {
        var text = TextCleanup.clean(input)
        text = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        if let first = text.first, first.isLowercase {
            text.replaceSubrange(text.startIndex...text.startIndex, with: String(first).uppercased())
        }
        if let last = text.last, !".?!".contains(last) {
            text.append(".")
        }
        return text
    }
}

enum PolishError: LocalizedError {
    case emptyInput

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "There is no text to polish yet."
        }
    }
}
