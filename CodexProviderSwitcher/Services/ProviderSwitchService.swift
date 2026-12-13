import Foundation
import OSLog

public struct SwitchContext: Sendable {
    public var settings: AppSettings
    public var progress: @Sendable (SwitchState) async -> Void
    /// Asked before quitting Codex. Parameter: whether Codex is currently running.
    public var confirm: @Sendable (_ codexRunning: Bool) async -> Bool

    public init(
        settings: AppSettings,
        progress: @escaping @Sendable (SwitchState) async -> Void = { _ in },
        confirm: @escaping @Sendable (Bool) async -> Bool = { _ in true }
    ) {
        self.settings = settings
        self.progress = progress
        self.confirm = confirm
    }
}

/// Abstraction so that a future App-Server based (restart-free) switcher can replace
/// the config-file based one.
public protocol ProviderSwitching: Sendable {
    func switchProvider(to profile: ProviderProfile, context: SwitchContext) async throws -> SwitchOutcome
}

/// Switches providers by editing config.toml and restarting the Codex app.
/// Actor isolation + `busy` flag reject concurrent switches.
public actor ConfigBasedProviderSwitcher: ProviderSwitching {
    public let paths: CodexPaths
    private let settingsRepository: SettingsRepository
    private let backupManager: BackupManager
    private let processManager: CodexProcessManager
    private let awsAuth: AWSAuthService
    private var busy = false
    private let logger = Logger(subsystem: "CodexProviderSwitcher", category: "Switch")

    public init(
        paths: CodexPaths,
        settingsRepository: SettingsRepository,
        backupManager: BackupManager,
        processManager: CodexProcessManager,
        awsAuth: AWSAuthService
    ) {
        self.paths = paths
        self.settingsRepository = settingsRepository
        self.backupManager = backupManager
        self.processManager = processManager
        self.awsAuth = awsAuth
    }

    private var repository: CodexConfigRepository { CodexConfigRepository(paths: paths) }
    private var environment: CodexEnvironmentManager { CodexEnvironmentManager(paths: paths) }

    public var isBusy: Bool { busy }

    // MARK: Dry run

    public func preview(to profile: ProviderProfile) throws -> SwitchPlan {
        let config = try loadConfig()
        return try ProviderManager.plan(config: config, target: profile, store: settingsRepository.loadProfiles())
    }

    // MARK: Switch

    public func switchProvider(to profile: ProviderProfile, context: SwitchContext) async throws -> SwitchOutcome {
        guard !busy else { throw SwitcherError.switchInProgress }
        busy = true
        defer { busy = false }
        do {
            let outcome = try await performSwitch(to: profile, context: context)
            await context.progress(.idle)
            return outcome
        } catch {
            await context.progress(.failed(error.localizedDescription))
            throw error
        }
    }

    private func loadConfig() throws(SwitcherError) -> CodexConfigSnapshot {
        do {
            return try repository.load()
        } catch let error as SwitcherError {
            throw error
        } catch {
            throw .configWriteFailed("Cannot read config.toml: \(error.localizedDescription)")
        }
    }

    private func performSwitch(to profile: ProviderProfile, context: SwitchContext) async throws -> SwitchOutcome {
        let settings = context.settings
        let target = profile.provider

        // 1. Validate target settings against the current config.
        await context.progress(.validating)
        if let restriction = repository.managedPolicyRestriction() {
            throw SwitcherError.managedPolicy(restriction)
        }
        var store = settingsRepository.loadProfiles()
        let initial = try loadConfig()
        let prePlan = try ProviderManager.plan(config: initial, target: profile, store: store)
        var warnings = prePlan.warnings + environment.warnings(for: target, profile: profile)
        if target == .openai {
            let auth = repository.chatGPTAuthState()
            if auth != .chatGPT {
                warnings.append("ChatGPT login: \(auth.label). Codex may ask you to sign in.")
            }
        }

        // 2. AWS authentication.
        if target.isBedrock && settings.verifyAWSBeforeSwitch {
            await context.progress(.checkingAuthentication)
            let status = await awsAuth.checkIdentity(profile: prePlan.awsProfile, region: prePlan.awsRegion)
            switch status {
            case .authenticated: break
            case .unavailable: throw SwitcherError.awsCLINotFound
            default: throw SwitcherError.awsAuthenticationFailed(status.label)
            }
        }

        // 3–6. Quit Codex (normal quit only).
        let app = await processManager.locate()
        let wasRunning: Bool
        if let app { wasRunning = await processManager.isRunning(app) } else { wasRunning = false }
        let shouldLaunch = settings.relaunchPolicy == .always || (settings.relaunchPolicy == .ifWasRunning && wasRunning)
        if shouldLaunch && app == nil { throw SwitcherError.codexNotInstalled }

        let needsConfirm = settings.confirmPolicy == .always || (settings.confirmPolicy == .whenCodexRunning && wasRunning)
        if needsConfirm, !(await context.confirm(wasRunning)) {
            throw SwitcherError.cancelled
        }
        if wasRunning, let app {
            await context.progress(.stoppingCodex)
            guard await processManager.quit(app, timeout: settings.quitTimeoutSeconds) else {
                throw SwitcherError.codexQuitFailed
            }
        }

        // 7. Re-read: Codex may have written config.toml on quit.
        let latest = try loadConfig()
        let plan = try ProviderManager.plan(config: latest, target: profile, store: store)

        // 8. Backup.
        await context.progress(.backingUp)
        let backup: BackupMetadata
        do {
            backup = try backupManager.backup(latest, sourcePath: paths.config.path, provider: plan.from.rawID, reason: "switch to \(target.rawValue)")
        } catch {
            throw SwitcherError.backupFailed(error.localizedDescription)
        }
        var transaction = SwitchTransaction(
            id: UUID(), startedAt: Date(), target: target.rawValue, previous: plan.from.rawID,
            configPath: paths.config.path, backupID: backup.id, phase: .backedUp
        )
        try? settingsRepository.save(transaction)

        // 9–12. Write (syntax-validated, conflict-checked, atomic).
        await context.progress(.updatingConfiguration)
        if plan.hasChanges {
            do {
                try repository.write(plan.newText, expectedHash: latest.hash)
            } catch {
                settingsRepository.clearTransaction()
                throw error
            }
        }
        store.snapshots[plan.from.rawID] = plan.capturedSnapshot
        try? settingsRepository.save(store)
        transaction.phase = .configWritten
        try? settingsRepository.save(transaction)
        logger.info("config.toml switched \(plan.from.rawID, privacy: .public) → \(target.rawValue, privacy: .public)")

        // 13. Launch, rolling back on failure.
        var relaunched = false
        if shouldLaunch, let app {
            await context.progress(.launchingCodex)
            do {
                try await processManager.launch(app, timeout: settings.launchTimeoutSeconds)
                relaunched = true
                transaction.phase = .launched
                try? settingsRepository.save(transaction)
            } catch {
                await context.progress(.rollingBack)
                var rolledBack = true
                if plan.hasChanges {
                    do {
                        try repository.write(latest.text, expectedHash: nil)
                    } catch {
                        rolledBack = false
                    }
                }
                if rolledBack { settingsRepository.clearTransaction() }
                logger.error("Codex launch failed; rolled back: \(rolledBack)")
                throw SwitcherError.codexLaunchFailed(error.localizedDescription, rolledBack: rolledBack)
            }
        }

        // 14. Verify the file still says what we wrote.
        await context.progress(.verifying)
        if let after = try? loadConfig() {
            let state = CodexConfigState.read(after)
            if state.provider.rawID != target.rawValue {
                warnings.append("config.toml now reports \(state.provider.rawID); Codex may have rewritten it.")
            }
        }
        if relaunched {
            warnings.append("Codex was relaunched. The provider connection itself is verified only when you start a new session.")
        }
        settingsRepository.clearTransaction()
        return SwitchOutcome(from: plan.from, to: target, backupID: backup.id, codexRelaunched: relaunched, warnings: warnings)
    }

    // MARK: Restore

    /// Restores a backup (taking a fresh backup of the current file first).
    public func restore(backupID: String, context: SwitchContext) async throws {
        guard !busy else { throw SwitcherError.switchInProgress }
        busy = true
        defer { busy = false }
        do {
            try await performRestore(backupID: backupID, context: context)
            await context.progress(.idle)
        } catch {
            await context.progress(.failed(error.localizedDescription))
            throw error
        }
    }

    private func performRestore(backupID: String, context: SwitchContext) async throws {
        let settings = context.settings
        await context.progress(.validating)
        let content = try backupManager.content(of: backupID)
        do { _ = try TOMLDocument(content) } catch { throw SwitcherError.configSyntax(error.description) }

        let app = await processManager.locate()
        let wasRunning: Bool
        if let app { wasRunning = await processManager.isRunning(app) } else { wasRunning = false }
        if wasRunning {
            guard await context.confirm(true) else { throw SwitcherError.cancelled }
            await context.progress(.stoppingCodex)
            guard let app, await processManager.quit(app, timeout: settings.quitTimeoutSeconds) else {
                throw SwitcherError.codexQuitFailed
            }
        }
        let latest = try loadConfig()
        await context.progress(.backingUp)
        do {
            try backupManager.backup(latest, sourcePath: paths.config.path, provider: CodexConfigState.read(latest).provider.rawID, reason: "before restoring \(backupID)")
        } catch {
            throw SwitcherError.backupFailed(error.localizedDescription)
        }
        await context.progress(.updatingConfiguration)
        try repository.write(content, expectedHash: latest.hash)
        settingsRepository.clearTransaction()
        if wasRunning && settings.relaunchPolicy != .never, let app {
            await context.progress(.launchingCodex)
            try await processManager.launch(app, timeout: settings.launchTimeoutSeconds)
        }
    }

    // MARK: Restart only

    public func restartCodex(context: SwitchContext) async throws {
        guard !busy else { throw SwitcherError.switchInProgress }
        busy = true
        defer { busy = false }
        do {
            guard let app = await processManager.locate() else { throw SwitcherError.codexNotInstalled }
            if await processManager.isRunning(app) {
                guard await context.confirm(true) else { throw SwitcherError.cancelled }
                await context.progress(.stoppingCodex)
                guard await processManager.quit(app, timeout: context.settings.quitTimeoutSeconds) else {
                    throw SwitcherError.codexQuitFailed
                }
            }
            await context.progress(.launchingCodex)
            try await processManager.launch(app, timeout: context.settings.launchTimeoutSeconds)
            await context.progress(.idle)
        } catch {
            await context.progress(.failed(error.localizedDescription))
            throw error
        }
    }
}
