import Foundation

/// Why an answer failed, and what the user can do next.
struct Failure: Equatable {
    enum Action: Equatable {
        /// Ask the same question again with this model.
        case send(ModelChoice)
        case setAPIKey

        func label(after failed: ModelChoice) -> String {
            switch self {
            case .setAPIKey: return "API キーを設定"
            case .send(let model) where model == failed: return "もう一度送る"
            case .send(.sonnet): return "Claude で送る"
            case .send(let model): return "\(model.name)で送る"
            }
        }
    }

    var title: String
    var message: String
    var detail: String
    var actions: [Action]

    static func of(_ error: Error, model: ModelChoice,
                   available: [ModelChoice] = ModelChoice.available) -> Failure {
        let title: String
        var message = "質問は残っています。別のモデルで送り直せます。"
        var detail = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        var actions: [Action]
        if case ClaudeError.noAPIKey = error {
            title = "API キーがありません"
            message = "キーを保存すると、同じ質問を送ります。"
            detail = ""
            actions = [.setAPIKey, .send(.appleOnDevice)]
        } else {
            switch model {
            case .applePCC:
                title = "Private Cloud Compute が応答しません"
                actions = [.send(.appleOnDevice), .send(.sonnet)]
            case .claudeCode:
                title = "Claude Code に聞けませんでした"
                if case ClaudeCodeError.notLoggedIn = error {
                    message = "ターミナルで claude を起動し、/login でログインしてから送り直してください。"
                }
                actions = [.send(model), .send(.sonnet)]
            case .appleOnDevice:
                title = "オンデバイスのモデルで答えられませんでした"
                actions = [.send(.sonnet)]
            case .sonnet, .opus:
                title = "Claude に聞けませんでした"
                message = "質問は残っています。もう一度送るか、別のモデルで送れます。"
                actions = [.send(model), .send(.appleOnDevice)]
            }
        }
        actions = actions.filter {
            if case .send(let choice) = $0 { return available.contains(choice) }
            return true
        }
        return Failure(title: title, message: message, detail: detail, actions: actions)
    }
}
