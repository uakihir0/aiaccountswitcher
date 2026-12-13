import Foundation

/// Distinguishes "leave as remembered", "remove the key" and "set explicitly".
public enum ManagedOverride<Value: Codable & Sendable & Equatable>: Codable, Sendable, Equatable {
    /// Use the value remembered for this provider (or first-use default).
    case inherit
    /// Remove the key so Codex uses its built-in default.
    case remove
    case set(Value)

    public var setValue: Value? {
        if case .set(let v) = self { return v }
        return nil
    }
}

public struct ProviderProfile: Codable, Identifiable, Sendable, Equatable {
    public var id: UUID
    public var name: String
    public var provider: Provider

    public var model: ManagedOverride<String>
    public var reasoningEffort: ManagedOverride<String>
    public var fastMode: ManagedOverride<Bool>
    public var webSearch: ManagedOverride<String>

    /// Written to `[model_providers.<id>.aws]` when switching. nil/empty = keep config value.
    public var awsProfile: String?
    public var awsRegion: String?

    public init(
        id: UUID = UUID(),
        name: String? = nil,
        provider: Provider,
        model: ManagedOverride<String> = .inherit,
        reasoningEffort: ManagedOverride<String> = .inherit,
        fastMode: ManagedOverride<Bool> = .inherit,
        webSearch: ManagedOverride<String> = .inherit,
        awsProfile: String? = nil,
        awsRegion: String? = nil
    ) {
        self.id = id
        self.name = name ?? provider.displayName
        self.provider = provider
        self.model = model
        self.reasoningEffort = reasoningEffort
        self.fastMode = fastMode
        self.webSearch = webSearch
        self.awsProfile = awsProfile
        self.awsRegion = awsRegion
    }

    /// Overrides as raw TOML values keyed by managed key (nil = remove).
    public var overrides: [String: String?] {
        var result: [String: String?] = [:]
        func add<V>(_ key: String, _ o: ManagedOverride<V>, encode: (V) -> String) {
            switch o {
            case .inherit: break
            case .remove: result[key] = .some(nil)
            case .set(let v): result[key] = .some(encode(v))
            }
        }
        add(ManagedKeys.model, model, encode: TOMLFormat.quote)
        add(ManagedKeys.reasoningEffort, reasoningEffort, encode: TOMLFormat.quote)
        add(ManagedKeys.fastMode, fastMode) { $0 ? "true" : "false" }
        add(ManagedKeys.webSearch, webSearch, encode: TOMLFormat.quote)
        return result
    }

    public static func defaults() -> [ProviderProfile] {
        Provider.allCases.map { ProviderProfile(provider: $0) }
    }
}
