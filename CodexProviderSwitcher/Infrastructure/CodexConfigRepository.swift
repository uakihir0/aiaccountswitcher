import CryptoKit
import Foundation

/// Immutable view of config.toml at one point in time.
public struct CodexConfigSnapshot: Sendable {
    public let exists: Bool
    public let text: String
    public let hash: String

    public init(exists: Bool, text: String) {
        self.exists = exists
        self.text = text
        self.hash = Self.hash(text)
    }

    public static func hash(_ text: String) -> String {
        SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public func editor() throws(SwitcherError) -> TOMLEditor {
        do {
            return try TOMLEditor(text: text)
        } catch {
            throw .configSyntax(error.description)
        }
    }
}

/// Facts read from config.toml that drive the menu bar display.
public struct CodexConfigState: Equatable, Sendable {
    public var provider: ProviderIdentity
    /// false when `model_provider` is absent (Codex defaults to `openai`).
    public var providerIsExplicit: Bool
    public var model: String?
    public var reasoningEffort: String?
    public var aws: [Provider: AWSSettings]
    /// Active `profile = "..."` that overrides managed keys — switching is unsafe.
    public var activeProfileOverrides: [String]
    public var syntaxError: String?

    public struct AWSSettings: Equatable, Sendable {
        public var profile: String?
        public var region: String?
    }

    public static func read(_ snapshot: CodexConfigSnapshot) -> CodexConfigState {
        do {
            return read(try TOMLDocument(snapshot.text))
        } catch {
            return CodexConfigState(provider: .known(.openai), providerIsExplicit: false, aws: [:], activeProfileOverrides: [], syntaxError: error.description)
        }
    }

    public static func read(_ doc: TOMLDocument) -> CodexConfigState {
        let raw = doc.value(at: [ManagedKeys.modelProvider])?.stringValue
        var aws: [Provider: AWSSettings] = [:]
        for p in Provider.allCases where p.isBedrock {
            aws[p] = AWSSettings(
                profile: doc.value(at: ManagedKeys.awsPath(p, "profile"))?.stringValue,
                region: doc.value(at: ManagedKeys.awsPath(p, "region"))?.stringValue
            )
        }
        var overrides: [String] = []
        if let active = doc.value(at: ["profile"])?.stringValue,
           let table = doc.value(at: ["profiles", active])?.tableValue {
            for key in [ManagedKeys.modelProvider] + ManagedKeys.perProvider where table.value(at: ManagedKeys.path(key)) != nil {
                overrides.append("profiles.\(active).\(key)")
            }
        }
        return CodexConfigState(
            provider: ProviderIdentity(rawID: raw ?? Provider.openai.rawValue),
            providerIsExplicit: raw != nil,
            model: doc.value(at: [ManagedKeys.model])?.stringValue,
            reasoningEffort: doc.value(at: [ManagedKeys.reasoningEffort])?.stringValue,
            aws: aws,
            activeProfileOverrides: overrides,
            syntaxError: nil
        )
    }
}

public struct CodexConfigRepository: Sendable {
    public let paths: CodexPaths

    public init(paths: CodexPaths) {
        self.paths = paths
    }

    public func load() throws -> CodexConfigSnapshot {
        let url = paths.config
        guard FileManager.default.fileExists(atPath: url.path) else {
            return CodexConfigSnapshot(exists: false, text: "")
        }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw SwitcherError.configSyntax("config.toml is not valid UTF-8")
        }
        return CodexConfigSnapshot(exists: true, text: text)
    }

    /// Atomically replaces config.toml, but only if it still matches `expectedHash`
    /// (`nil` skips the conflict check — used for rollbacks).
    public func write(_ text: String, expectedHash: String?) throws(SwitcherError) {
        do {
            _ = try TOMLDocument(text)
        } catch {
            throw .configSyntax(error.description)
        }
        if let expectedHash {
            let current: CodexConfigSnapshot
            do {
                current = try load()
            } catch {
                throw .configWriteFailed(error.localizedDescription)
            }
            guard current.hash == expectedHash else { throw .configConflict }
        }
        do {
            try FileManager.default.createDirectory(at: paths.home, withIntermediateDirectories: true)
            try AtomicFileWriter.write(Data(text.utf8), to: paths.config)
        } catch {
            throw .configWriteFailed(error.localizedDescription)
        }
    }

    /// Reads only `auth_mode` / presence of an API key from auth.json.
    /// Tokens are never read into memory beyond JSON decoding and never logged.
    public func chatGPTAuthState() -> ChatGPTAuthState {
        guard let data = try? Data(contentsOf: paths.auth) else {
            return .unknown("auth.json not found (credentials may be stored in the keychain)")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return .unknown("auth.json could not be parsed")
        }
        let mode = json["auth_mode"] as? String
        let hasAPIKey = (json["OPENAI_API_KEY"] as? String).map { !$0.isEmpty } ?? false
        let hasTokens = json["tokens"] is [String: Any]
        if mode == "chatgpt" || (mode == nil && hasTokens) { return .chatGPT }
        if mode == "apikey" || hasAPIKey { return .apiKey }
        return .notLoggedIn
    }

    /// Returns a description of a managed policy pinning `model_provider`, if any.
    public func managedPolicyRestriction() -> String? {
        for url in paths.managedConfigCandidates {
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  let doc = try? TOMLDocument(text) else { continue }
            if let pinned = doc.value(at: [ManagedKeys.modelProvider])?.stringValue {
                return "\(url.path) sets model_provider = \"\(pinned)\""
            }
        }
        return nil
    }
}
