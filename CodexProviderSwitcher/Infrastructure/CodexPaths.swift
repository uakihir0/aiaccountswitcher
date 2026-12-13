import Foundation

public struct CodexPaths: Sendable, Equatable {
    public let home: URL

    public init(home: URL) {
        self.home = home.standardizedFileURL
    }

    /// Resolution order: explicit setting → `CODEX_HOME` → `~/.codex`.
    public static func resolve(override: String?, environment: [String: String] = ProcessInfo.processInfo.environment) -> CodexPaths {
        if let override, !override.trimmingCharacters(in: .whitespaces).isEmpty {
            return CodexPaths(home: URL(fileURLWithPath: (override as NSString).expandingTildeInPath, isDirectory: true))
        }
        if let env = environment["CODEX_HOME"], !env.isEmpty {
            return CodexPaths(home: URL(fileURLWithPath: (env as NSString).expandingTildeInPath, isDirectory: true))
        }
        return CodexPaths(home: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex", isDirectory: true))
    }

    public var config: URL { home.appendingPathComponent("config.toml") }
    public var auth: URL { home.appendingPathComponent("auth.json") }
    public var env: URL { home.appendingPathComponent(".env") }
    public var managedConfigCandidates: [URL] {
        [
            URL(fileURLWithPath: "/etc/codex/managed_config.toml"),
            URL(fileURLWithPath: "/etc/codex/requirements.toml"),
            home.appendingPathComponent("managed_config.toml"),
        ]
    }
}

public enum AppSupportPaths {
    public static func directory(fileManager: FileManager = .default) -> URL {
        let base = fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("CodexProviderSwitcher", isDirectory: true)
    }
}
