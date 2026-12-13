import AppKit
import OSLog

public struct CodexAppInfo: Sendable, Equatable {
    public var url: URL
    public var bundleIdentifier: String
    public var name: String
    public var version: String?
}

/// Locates, quits and launches the Codex desktop app by bundle identifier.
/// Never force-kills, never touches CLI processes or other agents.
@MainActor
public final class CodexProcessManager {
    /// Bundle identifiers of the Codex desktop app (it ships as "ChatGPT.app"/"Codex.app").
    public static let knownBundleIdentifiers = ["com.openai.codex"]

    public var appPathOverride: String?
    private let logger = Logger(subsystem: "CodexProviderSwitcher", category: "Process")

    public init(appPathOverride: String? = nil) {
        self.appPathOverride = appPathOverride
    }

    public func locate() -> CodexAppInfo? {
        if let override = appPathOverride.nonEmpty {
            return info(for: URL(fileURLWithPath: (override as NSString).expandingTildeInPath))
        }
        for id in Self.knownBundleIdentifiers {
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id), let info = info(for: url) {
                return info
            }
        }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        for path in ["/Applications/Codex.app", "\(home)/Applications/Codex.app"] {
            if let info = info(for: URL(fileURLWithPath: path)) { return info }
        }
        return nil
    }

    private func info(for url: URL) -> CodexAppInfo? {
        guard let bundle = Bundle(url: url), let id = bundle.bundleIdentifier else { return nil }
        let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? url.deletingPathExtension().lastPathComponent
        return CodexAppInfo(url: url, bundleIdentifier: id, name: name, version: bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    }

    public func runningInstances(of app: CodexAppInfo) -> [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: app.bundleIdentifier).filter { !$0.isTerminated }
    }

    public func isRunning(_ app: CodexAppInfo) -> Bool {
        !runningInstances(of: app).isEmpty
    }

    /// Requests a normal quit (Apple Event) and waits. Returns false on timeout.
    public func quit(_ app: CodexAppInfo, timeout: TimeInterval) async -> Bool {
        let instances = runningInstances(of: app)
        guard !instances.isEmpty else { return true }
        logger.info("Requesting Codex to quit (\(instances.count) instance(s))")
        for instance in instances { _ = instance.terminate() }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if instances.allSatisfy(\.isTerminated) { return true }
            try? await Task.sleep(for: .milliseconds(250))
        }
        let ok = instances.allSatisfy(\.isTerminated)
        if !ok { logger.error("Codex did not quit within \(timeout)s") }
        return ok
    }

    /// Launches Codex and waits until it has finished launching and survived
    /// a short grace period (detects crash-on-start caused by a bad config).
    public func launch(_ app: CodexAppInfo, timeout: TimeInterval, activate: Bool = true) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = activate
        let running = try await NSWorkspace.shared.openApplication(at: app.url, configuration: configuration)
        let deadline = Date().addingTimeInterval(timeout)
        while !running.isFinishedLaunching && !running.isTerminated && Date() < deadline {
            try? await Task.sleep(for: .milliseconds(250))
        }
        if running.isTerminated { throw LaunchError("Codex exited during launch") }
        guard running.isFinishedLaunching else { throw LaunchError("Codex did not finish launching within \(Int(timeout))s") }
        try? await Task.sleep(for: .seconds(2))
        if running.isTerminated { throw LaunchError("Codex exited right after launch") }
        logger.info("Codex launched (pid \(running.processIdentifier))")
    }

    public func open(_ app: CodexAppInfo) async throws {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: configuration)
    }

    public struct LaunchError: Error, LocalizedError {
        public let message: String
        init(_ message: String) { self.message = message }
        public var errorDescription: String? { message }
    }
}
