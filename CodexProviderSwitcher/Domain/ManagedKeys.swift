import Foundation

/// Keys in config.toml whose values are remembered per provider and swapped on switch.
public enum ManagedKeys {
    public static let modelProvider = "model_provider"
    public static let model = "model"
    public static let reasoningEffort = "model_reasoning_effort"
    public static let reasoningSummary = "model_reasoning_summary"
    public static let contextWindow = "model_context_window"
    public static let autoCompactTokenLimit = "model_auto_compact_token_limit"
    public static let modelCatalogJSON = "model_catalog_json"
    public static let serviceTier = "service_tier"
    public static let fastMode = "features.fast_mode"
    public static let webSearch = "web_search"

    /// Swapped per provider (dotted notation = nested key path).
    public static let perProvider: [String] = [
        model, reasoningEffort, reasoningSummary, contextWindow, autoCompactTokenLimit,
        modelCatalogJSON, serviceTier, fastMode, webSearch,
    ]

    public static func path(_ key: String) -> [String] {
        key.split(separator: ".").map(String.init)
    }

    public static func awsPath(_ provider: Provider, _ field: String) -> [String] {
        ["model_providers", provider.rawValue, "aws", field]
    }
}

/// Values (raw TOML expressions) of the managed keys at a point in time.
/// A key missing from `values` was absent from config.toml.
public struct KeySnapshot: Codable, Equatable, Sendable {
    public var values: [String: String]
    public var capturedAt: Date

    public init(values: [String: String], capturedAt: Date = Date()) {
        self.values = values
        self.capturedAt = capturedAt
    }
}
