import Foundation

public enum SwitchState: Equatable, Sendable {
    case idle
    case validating
    case checkingAuthentication
    case stoppingCodex
    case backingUp
    case updatingConfiguration
    case launchingCodex
    case verifying
    case rollingBack
    case failed(String)

    public var isBusy: Bool {
        switch self {
        case .idle, .failed: return false
        default: return true
        }
    }

    public var label: String {
        switch self {
        case .idle: return "Idle"
        case .validating: return "Validating…"
        case .checkingAuthentication: return "Checking AWS authentication…"
        case .stoppingCodex: return "Quitting Codex…"
        case .backingUp: return "Backing up config.toml…"
        case .updatingConfiguration: return "Updating config.toml…"
        case .launchingCodex: return "Launching Codex…"
        case .verifying: return "Verifying…"
        case .rollingBack: return "Rolling back…"
        case .failed(let message): return "Failed: \(message)"
        }
    }
}

public struct SwitchOutcome: Sendable, Equatable {
    public var from: ProviderIdentity
    public var to: Provider
    public var backupID: String?
    public var codexRelaunched: Bool
    /// Process launched; the provider connection itself is not verified.
    public var warnings: [String]
}

/// Persisted while a switch is in flight so that an interrupted switch can be recovered.
public struct SwitchTransaction: Codable, Sendable, Equatable {
    public enum Phase: String, Codable, Sendable {
        case started, backedUp, configWritten, launched
    }

    public var id: UUID
    public var startedAt: Date
    public var target: String
    public var previous: String
    public var configPath: String
    public var backupID: String?
    public var phase: Phase
}
