import Foundation

enum ModelChoice: String, CaseIterable {
    case sonnet = "claude-sonnet-5-5"
    case opus = "claude-opus-5-5"

    static let defaultsKey = "kore.model"

    var title: String { self == .sonnet ? "Sonnet 5.5 (default)" : "Opus 5.5" }

    static var current: ModelChoice {
        get { UserDefaults.standard.string(forKey: defaultsKey).flatMap(ModelChoice.init(rawValue:)) ?? .sonnet }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }
}
