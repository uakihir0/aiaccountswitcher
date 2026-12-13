import Foundation

/// Codex built-in model providers supported by the switcher.
public enum Provider: String, Codable, Sendable, CaseIterable, Identifiable {
    case openai = "openai"
    case bedrockRuntime = "amazon-bedrock-runtime"
    case bedrockMantle = "amazon-bedrock"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openai: return "ChatGPT Subscription"
        case .bedrockRuntime: return "Amazon Bedrock Runtime"
        case .bedrockMantle: return "Amazon Bedrock Mantle"
        }
    }

    public var shortName: String {
        switch self {
        case .openai: return "GPT"
        case .bedrockRuntime: return "AWS"
        case .bedrockMantle: return "AWS·M"
        }
    }

    public var isBedrock: Bool { self != .openai }

    /// Defaults applied the first time the switcher moves to a provider for which
    /// no snapshot of the managed keys exists yet. Keys not listed are removed.
    public var firstUseDefaults: [String: String] {
        switch self {
        case .openai: return [:]
        case .bedrockRuntime, .bedrockMantle: return [ManagedKeys.webSearch: TOMLFormat.quote("disabled")]
        }
    }
}

/// Provider as found in config.toml — may be an ID this app does not manage.
public enum ProviderIdentity: Equatable, Sendable, Hashable {
    case known(Provider)
    case unknown(String)

    public init(rawID: String) {
        if let p = Provider(rawValue: rawID) { self = .known(p) } else { self = .unknown(rawID) }
    }

    public var rawID: String {
        switch self {
        case .known(let p): return p.rawValue
        case .unknown(let id): return id
        }
    }

    public var provider: Provider? {
        if case .known(let p) = self { return p }
        return nil
    }

    public var displayName: String {
        switch self {
        case .known(let p): return p.displayName
        case .unknown(let id): return "Unknown provider (\(id))"
        }
    }
}
