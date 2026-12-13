import Foundation

/// Result of computing a switch without touching the filesystem.
public struct SwitchPlan: Sendable {
    public let from: ProviderIdentity
    public let to: Provider
    public let originalText: String
    public let newText: String
    /// Managed-key values of the provider being left, to remember for later.
    public let capturedSnapshot: KeySnapshot
    /// Effective AWS settings for Bedrock targets (after applying the profile).
    public let awsProfile: String?
    public let awsRegion: String?
    public let usedSnapshot: Bool
    public let warnings: [String]

    public var hasChanges: Bool { originalText != newText }
}

/// Pure planning logic: which managed keys change when moving between providers.
public enum ProviderManager {
    public static func captureSnapshot(_ editor: TOMLEditor) -> KeySnapshot {
        var values: [String: String] = [:]
        for key in ManagedKeys.perProvider {
            if let v = editor.value(at: ManagedKeys.path(key)) {
                values[key] = v.tomlRepresentation
            }
        }
        return KeySnapshot(values: values)
    }

    public static func plan(config: CodexConfigSnapshot, target profile: ProviderProfile, store: ProfilesStore) throws(SwitcherError) -> SwitchPlan {
        var editor = try config.editor()
        let state = CodexConfigState.read(editor.document)
        if !state.activeProfileOverrides.isEmpty {
            throw .unsupportedConfiguration(
                "The active Codex profile overrides managed keys (\(state.activeProfileOverrides.joined(separator: ", "))). Remove `profile` from config.toml or move these keys to the top level."
            )
        }

        let target = profile.provider
        let current = state.provider
        let captured = captureSnapshot(editor)

        // Desired values for every per-provider key (nil = absent).
        var desired: [String: String?] = [:]
        let remembered: KeySnapshot?
        if current.rawID == target.rawValue {
            remembered = captured
        } else {
            remembered = store.snapshots[target.rawValue]
        }
        let base = remembered?.values ?? target.firstUseDefaults
        for key in ManagedKeys.perProvider {
            desired[key] = .some(base[key])
        }
        for (key, value) in profile.overrides {
            desired[key] = .some(value)
        }

        var warnings: [String] = []
        do {
            for key in ManagedKeys.perProvider {
                let value = desired[key] ?? nil
                if value != captured.values[key] {
                    try editor.apply(ManagedKeys.path(key), rawValue: value)
                }
            }
            try editor.set([ManagedKeys.modelProvider], string: target.rawValue)
        } catch {
            throw .configEdit(error.description)
        }

        var awsProfile: String?
        var awsRegion: String?
        if target.isBedrock {
            let existing = state.aws[target] ?? .init()
            awsProfile = profile.awsProfile.nonEmpty ?? existing.profile
            awsRegion = profile.awsRegion.nonEmpty ?? existing.region
            guard awsRegion != nil else {
                throw .invalidProfile("Set an AWS region for \(target.displayName) in Settings › Amazon Bedrock.")
            }
            do {
                if let p = profile.awsProfile.nonEmpty, p != existing.profile {
                    try editor.set(ManagedKeys.awsPath(target, "profile"), string: p)
                }
                if let r = profile.awsRegion.nonEmpty, r != existing.region {
                    try editor.set(ManagedKeys.awsPath(target, "region"), string: r)
                }
            } catch {
                throw .configEdit(error.description)
            }
            if awsProfile == nil {
                warnings.append("No AWS profile is set; Codex will use the default AWS credential chain.")
            }
            if editor.value(at: [ManagedKeys.model]) == nil {
                warnings.append("No model is set for \(target.displayName); Codex will pick its default for this provider.")
            }
        }

        return SwitchPlan(
            from: current,
            to: target,
            originalText: config.text,
            newText: editor.text,
            capturedSnapshot: captured,
            awsProfile: awsProfile,
            awsRegion: awsRegion,
            usedSnapshot: remembered != nil,
            warnings: warnings
        )
    }
}

extension Optional where Wrapped == String {
    var nonEmpty: String? {
        guard let s = self?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}
