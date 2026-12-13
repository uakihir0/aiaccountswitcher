import Foundation

public enum RelaunchPolicy: String, Codable, Sendable, CaseIterable, Identifiable {
    case always, ifWasRunning, never
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .always: return "Always launch Codex"
        case .ifWasRunning: return "Relaunch only if it was running"
        case .never: return "Never launch Codex"
        }
    }
}

public enum ConfirmPolicy: String, Codable, Sendable, CaseIterable, Identifiable {
    case always, whenCodexRunning, never
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .always: return "Always ask"
        case .whenCodexRunning: return "Ask when Codex is running"
        case .never: return "Never ask"
        }
    }
}

public struct AppSettings: Codable, Sendable, Equatable {
    public var relaunchPolicy: RelaunchPolicy = .ifWasRunning
    public var confirmPolicy: ConfirmPolicy = .whenCodexRunning
    public var notificationsEnabled = true
    public var showProviderNameInMenuBar = true
    /// nil = auto-detect by bundle identifier.
    public var codexAppPath: String?
    /// nil = `CODEX_HOME` env or `~/.codex`.
    public var codexHomePath: String?
    /// nil = auto-detect.
    public var awsCLIPath: String?
    public var verifyAWSBeforeSwitch = true
    public var quitTimeoutSeconds: Double = 20
    public var launchTimeoutSeconds: Double = 30

    public init() {}

    public init(from decoder: Decoder) throws {
        // Tolerate missing keys so that new settings never invalidate an old file.
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = AppSettings()
        relaunchPolicy = (try? c.decodeIfPresent(RelaunchPolicy.self, forKey: .relaunchPolicy)) ?? d.relaunchPolicy
        confirmPolicy = (try? c.decodeIfPresent(ConfirmPolicy.self, forKey: .confirmPolicy)) ?? d.confirmPolicy
        notificationsEnabled = (try? c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled)) ?? d.notificationsEnabled
        showProviderNameInMenuBar = (try? c.decodeIfPresent(Bool.self, forKey: .showProviderNameInMenuBar)) ?? d.showProviderNameInMenuBar
        codexAppPath = try? c.decodeIfPresent(String.self, forKey: .codexAppPath)
        codexHomePath = try? c.decodeIfPresent(String.self, forKey: .codexHomePath)
        awsCLIPath = try? c.decodeIfPresent(String.self, forKey: .awsCLIPath)
        verifyAWSBeforeSwitch = (try? c.decodeIfPresent(Bool.self, forKey: .verifyAWSBeforeSwitch)) ?? d.verifyAWSBeforeSwitch
        quitTimeoutSeconds = (try? c.decodeIfPresent(Double.self, forKey: .quitTimeoutSeconds)) ?? d.quitTimeoutSeconds
        launchTimeoutSeconds = (try? c.decodeIfPresent(Double.self, forKey: .launchTimeoutSeconds)) ?? d.launchTimeoutSeconds
    }
}

/// Per-provider profiles plus the remembered managed-key snapshots.
public struct ProfilesStore: Codable, Sendable, Equatable {
    public var profiles: [ProviderProfile]
    /// Keyed by provider ID (also for providers this app does not manage).
    public var snapshots: [String: KeySnapshot]

    public init(profiles: [ProviderProfile] = ProviderProfile.defaults(), snapshots: [String: KeySnapshot] = [:]) {
        self.profiles = profiles
        self.snapshots = snapshots
    }

    public func profile(for provider: Provider) -> ProviderProfile {
        profiles.first { $0.provider == provider } ?? ProviderProfile(provider: provider)
    }

    public mutating func update(_ profile: ProviderProfile) {
        if let i = profiles.firstIndex(where: { $0.id == profile.id }) {
            profiles[i] = profile
        } else {
            profiles.append(profile)
        }
    }
}
