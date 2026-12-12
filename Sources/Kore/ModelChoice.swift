import Foundation

enum Provider { case claude, apple }

enum ModelChoice: String, CaseIterable {
    case sonnet = "claude-sonnet-5-5"
    case opus = "claude-opus-5-5"
    case appleOnDevice = "apple-on-device"
    case applePCC = "apple-private-cloud"

    static let defaultsKey = "kore.model"

    var provider: Provider {
        switch self {
        case .sonnet, .opus: return .claude
        case .appleOnDevice, .applePCC: return .apple
        }
    }

    var title: String {
        switch self {
        case .sonnet: return "Claude Sonnet 5.5 (default)"
        case .opus: return "Claude Opus 5.5"
        case .appleOnDevice: return "Apple on-device (stays on this Mac)"
        case .applePCC: return "Apple Private Cloud Compute (sent to Apple)"
        }
    }

    /// Choices this Mac can run. Apple's models need macOS 27.2 and the FoundationModels SDK.
    static var available: [ModelChoice] {
        allCases.filter { $0.provider == .claude || AppleClient.isSupported }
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
