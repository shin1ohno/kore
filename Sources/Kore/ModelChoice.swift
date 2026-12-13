import Foundation

enum Provider { case claude, claudeCode, apple }

enum ModelChoice: String, CaseIterable {
    case sonnet = "claude-sonnet-5-5"
    case opus = "claude-opus-5-5"
    case claudeCode = "claude-code"
    case appleOnDevice = "apple-on-device"
    case applePCC = "apple-private-cloud"

    static let defaultsKey = "kore.model"

    var provider: Provider {
        switch self {
        case .sonnet, .opus: return .claude
        case .claudeCode: return .claudeCode
        case .appleOnDevice, .applePCC: return .apple
        }
    }

    var name: String {
        switch self {
        case .sonnet: return "Claude Sonnet 5.5"
        case .opus: return "Claude Opus 5.5"
        case .claudeCode: return "Claude Code"
        case .appleOnDevice: return "Apple オンデバイス"
        case .applePCC: return "Apple Private Cloud Compute"
        }
    }

    /// Where the pointed-at content goes, shown next to the model in the menu.
    var destination: String { destination(canSearch: Keychain.hasKey()) }

    func destination(canSearch: Bool) -> String {
        switch self {
        case .sonnet: return "Anthropic に送る"
        case .opus: return "Anthropic に送る。じっくり考える"
        case .claudeCode: return "接続ツールも使う"
        case .appleOnDevice: return canSearch ? "画像と文字は外に出ない。調べる語は Anthropic へ" : "この Mac の外に出ない"
        case .applePCC: return canSearch ? "Apple に送る。調べる語は Anthropic へ" : "Apple に送る"
        }
    }

    /// One line shown before sending.
    func sendNotice(hasImage: Bool, canSearch: Bool = Keychain.hasKey()) -> String {
        let search = canSearch ? "。調べるときは検索語を Anthropic に送ります" : ""
        let what = hasImage ? "画像と文字" : "文字"
        switch self {
        case .sonnet, .opus: return "\(what)を Anthropic に送ります。必要なら Web も検索します"
        case .claudeCode: return "\(what)を Claude Code に渡します。接続ツールやコマンドを使うことがあります"
        case .appleOnDevice: return "\(what)はこの Mac の外に出ません" + search
        case .applePCC: return "\(what)を Apple に送ります。必要ならウィンドウの文字と予定も送ります" + search
        }
    }

    var title: String { "\(name)（\(destination)）" }

    /// Choices this Mac can run. Apple's models need macOS 27.2 and the FoundationModels SDK.
    static var available: [ModelChoice] {
        allCases.filter {
            switch $0.provider {
            case .claude: return true
            case .claudeCode: return ClaudeCodeCommand.isInstalled
            case .apple: return AppleClient.isSupported
            }
        }
    }

    static var current: ModelChoice {
        get {
            let saved = UserDefaults.standard.string(forKey: defaultsKey).flatMap(ModelChoice.init(rawValue:))
            if let saved, available.contains(saved) { return saved }
            return .sonnet
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }
}
