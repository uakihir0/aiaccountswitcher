import AppKit
import CodexProviderSwitcherCore
import Observation
import OSLog

struct LogEntry: Identifiable, Equatable {
    enum Level: String { case info, warning, error }
    let id = UUID()
    let date = Date()
    let level: Level
    let message: String
}

@MainActor
@Observable
final class AppState {
    // MARK: Persisted
    var settings: AppSettings {
        didSet {
            guard settings != oldValue else { return }
            try? settingsRepository.save(settings)
            processManager.appPathOverride = settings.codexAppPath
            awsAuth.cliPathOverride = settings.awsCLIPath
            if settings.codexHomePath != oldValue.codexHomePath || settings.awsCLIPath != oldValue.awsCLIPath {
                rebuildServices()
            }
            notifications.enabled = settings.notificationsEnabled
            refresh()
        }
    }
    private(set) var profiles: ProfilesStore

    // MARK: Observed state
    private(set) var configState: CodexConfigState?
    private(set) var configError: String?
    private(set) var configHash: String?
    private(set) var switchState: SwitchState = .idle
    /// Provider currently being switched to (for inline progress in the panel).
    private(set) var switchingTarget: Provider?
    private(set) var lastError: String?
    private(set) var lastWarnings: [String] = []
    private(set) var codexApp: CodexAppInfo?
    private(set) var codexRunning = false
    /// Provider in config.toml when the running Codex instance was launched.
    private(set) var launchedWithProvider: String?
    private(set) var chatGPTAuth: ChatGPTAuthState = .unknown("not checked")
    private(set) var envWarnings: [String] = []
    private(set) var policyRestriction: String?
    private(set) var pendingTransaction: SwitchTransaction?
    private(set) var backups: [BackupMetadata] = []
    private(set) var awsStatus: [Provider: AuthenticationStatus] = [:]
    private(set) var awsProfiles: [String] = []
    private(set) var awsModels: [Provider: [String]] = [:]
    private(set) var awsCLIPath: String?
    private(set) var log: [LogEntry] = []
    var launchAtLogin: Bool = LoginItemService.isEnabled

    // MARK: Services
    private let settingsRepository = SettingsRepository()
    private let backupManager = BackupManager()
    private let processManager: CodexProcessManager
    private var awsAuth: AWSAuthService
    private let notifications: NotificationService
    private(set) var paths: CodexPaths
    private var switcher: ConfigBasedProviderSwitcher
    private var watcher: ConfigWatcher?
    private var workspaceObservers: [NSObjectProtocol] = []
    private let logger = Logger(subsystem: "CodexProviderSwitcher", category: "App")

    init() {
        let repository = SettingsRepository()
        let settings = repository.loadSettings()
        let processManager = CodexProcessManager(appPathOverride: settings.codexAppPath)
        let awsAuth = AWSAuthService(cliPathOverride: settings.awsCLIPath)
        let paths = CodexPaths.resolve(override: settings.codexHomePath)
        self.settings = settings
        self.profiles = repository.loadProfiles()
        self.processManager = processManager
        self.awsAuth = awsAuth
        self.notifications = NotificationService(enabled: settings.notificationsEnabled)
        self.paths = paths
        self.switcher = ConfigBasedProviderSwitcher(
            paths: paths, settingsRepository: repository, backupManager: BackupManager(),
            processManager: processManager, awsAuth: awsAuth
        )
    }

    // MARK: Lifecycle

    func start() {
        refresh()
        adoptAWSSettingsFromConfig()
        startWatcher()
        observeWorkspace()
        if codexRunning { launchedWithProvider = configState?.provider.rawID }
        if let tx = settingsRepository.loadTransaction() {
            pendingTransaction = tx
            append(.warning, "A previous switch to \(tx.target) was interrupted (phase: \(tx.phase.rawValue)).")
        }
        Task { awsCLIPath = await awsAuth.locateCLI()?.path }
    }

    private func rebuildServices() {
        paths = CodexPaths.resolve(override: settings.codexHomePath)
        switcher = ConfigBasedProviderSwitcher(
            paths: paths, settingsRepository: settingsRepository, backupManager: backupManager,
            processManager: processManager, awsAuth: awsAuth
        )
        startWatcher()
    }

    private func startWatcher() {
        watcher?.stop()
        let w = ConfigWatcher(url: paths.config) { [weak self] in
            Task { @MainActor in self?.configDidChangeOnDisk() }
        }
        w.start()
        watcher = w
    }

    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                let bundleID = app?.bundleIdentifier
                let launched = note.name == NSWorkspace.didLaunchApplicationNotification
                Task { @MainActor in self?.codexProcessChanged(bundleID: bundleID, launched: launched) }
            }
            workspaceObservers.append(token)
        }
    }

    private func codexProcessChanged(bundleID: String?, launched: Bool) {
        guard let bundleID, bundleID == codexApp?.bundleIdentifier || CodexProcessManager.knownBundleIdentifiers.contains(bundleID) else { return }
        refresh()
        launchedWithProvider = launched ? configState?.provider.rawID : nil
    }

    private func configDidChangeOnDisk() {
        let previousHash = configHash
        let previousProvider = configState?.provider
        refresh()
        guard configHash != previousHash, !switchState.isBusy else { return }
        append(.info, "config.toml changed outside the switcher.")
        if let now = configState?.provider, now != previousProvider {
            append(.warning, "Provider changed externally to \(now.rawID).")
            notifications.post(title: "Codex provider changed", body: "config.toml now uses \(now.displayName).")
        }
    }

    /// First run: remember the AWS profile/region already present in config.toml.
    private func adoptAWSSettingsFromConfig() {
        guard let state = configState else { return }
        for provider in Provider.allCases where provider.isBedrock {
            var profile = profiles.profile(for: provider)
            var changed = false
            if profile.awsProfile == nil, let p = state.aws[provider]?.profile { profile.awsProfile = p; changed = true }
            if profile.awsRegion == nil, let r = state.aws[provider]?.region { profile.awsRegion = r; changed = true }
            if changed { updateProfile(profile) }
        }
    }

    func refresh() {
        let repo = CodexConfigRepository(paths: paths)
        do {
            let snapshot = try repo.load()
            let state = CodexConfigState.read(snapshot)
            configState = state
            configHash = snapshot.hash
            configError = state.syntaxError
        } catch {
            configState = nil
            configError = error.localizedDescription
        }
        chatGPTAuth = repo.chatGPTAuthState()
        policyRestriction = repo.managedPolicyRestriction()
        codexApp = processManager.locate()
        codexRunning = codexApp.map(processManager.isRunning) ?? false
        if !codexRunning { launchedWithProvider = nil }
        if let provider = configState?.provider.provider {
            envWarnings = CodexEnvironmentManager(paths: paths).warnings(for: provider, profile: profiles.profile(for: provider))
        }
        backups = backupManager.list()
        profiles = settingsRepository.loadProfiles()
    }

    // MARK: Derived

    var currentProvider: ProviderIdentity? { configState?.provider }

    var restartPending: Bool {
        guard codexRunning, let launched = launchedWithProvider, let current = configState?.provider.rawID else { return false }
        return launched != current
    }

    var hasProblem: Bool {
        configError != nil || policyRestriction != nil || pendingTransaction != nil
            || !(configState?.activeProfileOverrides.isEmpty ?? true)
            || { if case .failed = switchState { return true } else { return false } }()
    }

    var menuBarSymbol: String {
        if switchState.isBusy { return "arrow.triangle.2.circlepath" }
        if hasProblem { return "exclamationmark.triangle.fill" }
        switch currentProvider {
        case .known(.openai): return "bubble.left.and.text.bubble.right.fill"
        case .known(.bedrockRuntime): return "cloud.fill"
        case .known(.bedrockMantle): return "cloud"
        case .unknown, nil: return "questionmark.circle"
        }
    }

    var menuBarTitle: String {
        if switchState.isBusy { return "…" }
        let base: String
        switch currentProvider {
        case .known(let p): base = p.shortName
        case .unknown: base = "?"
        case nil: base = "!"
        }
        return restartPending ? base + " ↻" : base
    }

    func profile(for provider: Provider) -> ProviderProfile {
        profiles.profile(for: provider)
    }

    /// Model that will be used for `provider`: live config for the current one,
    /// otherwise the explicit override or the remembered value.
    func displayModel(for provider: Provider) -> String? {
        if currentProvider == .known(provider) { return configState?.model }
        let profile = profiles.profile(for: provider)
        switch profile.model {
        case .set(let m): return m
        case .remove: return nil
        case .inherit:
            guard let raw = profiles.snapshots[provider.rawValue]?.values[ManagedKeys.model] else { return nil }
            return (try? TOMLDocument("v = \(raw)"))?.value(at: ["v"])?.stringValue
        }
    }

    /// Checks AWS credentials once per app session for endpoints not yet checked.
    func checkAWSIfNeeded() {
        for provider in Provider.allCases where provider.isBedrock {
            if awsStatus[provider] == nil || awsStatus[provider] == .unknown { checkAWS(provider) }
        }
    }

    func updateProfile(_ profile: ProviderProfile) {
        var store = settingsRepository.loadProfiles()
        store.update(profile)
        try? settingsRepository.save(store)
        profiles = store
    }

    // MARK: Actions

    private func makeContext() -> SwitchContext {
        SwitchContext(
            settings: settings,
            progress: { [weak self] state in
                await MainActor.run { self?.switchState = state }
            },
            confirm: { running in
                await MainActor.run { Self.confirmQuit(codexRunning: running) }
            }
        )
    }

    private static func confirmQuit(codexRunning: Bool) -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = codexRunning ? "Quit and relaunch Codex?" : "Switch the Codex provider?"
        alert.informativeText = codexRunning
            ? "Codex will be asked to quit normally so config.toml can be updated. Running tasks or unsent input may be interrupted."
            : "config.toml will be updated (a backup is taken first)."
        alert.addButton(withTitle: codexRunning ? "Quit & Switch" : "Switch")
        alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }

    func switchTo(_ provider: Provider) {
        guard !switchState.isBusy else {
            append(.warning, "Ignored: a switch is already in progress.")
            return
        }
        if currentProvider == .known(provider) && !restartPending { return }
        if currentProvider == .known(provider) && restartPending {
            restartCodex()
            return
        }
        let profile = profiles.profile(for: provider)
        let switcher = switcher
        let context = makeContext()
        lastError = nil
        switchingTarget = provider
        append(.info, "Switching to \(provider.displayName)…")
        Task {
            defer { switchingTarget = nil }
            do {
                let outcome = try await switcher.switchProvider(to: profile, context: context)
                lastWarnings = outcome.warnings
                append(.info, "Switched \(outcome.from.rawID) → \(outcome.to.rawValue) (backup \(outcome.backupID ?? "-")).")
                for w in outcome.warnings { append(.warning, w) }
                notifications.post(title: "Codex provider: \(provider.displayName)", body: outcome.codexRelaunched ? "Codex was relaunched." : "config.toml updated.")
            } catch SwitcherError.cancelled {
                switchState = .idle
                append(.info, "Switch cancelled.")
            } catch {
                lastError = error.localizedDescription
                append(.error, error.localizedDescription)
                notifications.post(title: "Provider switch failed", body: error.localizedDescription)
            }
            refresh()
        }
    }

    func restartCodex() {
        guard !switchState.isBusy else { return }
        let switcher = switcher
        let context = makeContext()
        Task {
            do {
                try await switcher.restartCodex(context: context)
                append(.info, "Codex restarted.")
            } catch SwitcherError.cancelled {
                switchState = .idle
            } catch {
                lastError = error.localizedDescription
                append(.error, error.localizedDescription)
            }
            refresh()
        }
    }

    func openCodex() {
        guard let app = codexApp else {
            lastError = SwitcherError.codexNotInstalled.localizedDescription
            return
        }
        Task {
            do { try await processManager.open(app) } catch { append(.error, error.localizedDescription) }
        }
    }

    func dismissError() {
        lastError = nil
        if case .failed = switchState { switchState = .idle }
    }

    func restore(backupID: String) {
        guard !switchState.isBusy else { return }
        let switcher = switcher
        let context = makeContext()
        Task {
            do {
                try await switcher.restore(backupID: backupID, context: context)
                pendingTransaction = nil
                append(.info, "Restored backup \(backupID).")
                notifications.post(title: "config.toml restored", body: "Backup \(backupID)")
            } catch SwitcherError.cancelled {
                switchState = .idle
            } catch {
                lastError = error.localizedDescription
                append(.error, error.localizedDescription)
            }
            refresh()
        }
    }

    func recoverPendingTransaction() {
        guard let id = pendingTransaction?.backupID else { dismissPendingTransaction(); return }
        restore(backupID: id)
    }

    func dismissPendingTransaction() {
        settingsRepository.clearTransaction()
        pendingTransaction = nil
    }

    // MARK: AWS

    func resolvedAWS(for provider: Provider) -> (profile: String?, region: String?) {
        let profile = profiles.profile(for: provider)
        let existing = configState?.aws[provider]
        let p = profile.awsProfile.flatMap { $0.isEmpty ? nil : $0 } ?? existing?.profile
        let r = profile.awsRegion.flatMap { $0.isEmpty ? nil : $0 } ?? existing?.region
        return (p, r)
    }

    func checkAWS(_ provider: Provider) {
        let (profile, region) = resolvedAWS(for: provider)
        awsStatus[provider] = .checking
        let aws = awsAuth
        Task {
            awsStatus[provider] = await aws.checkIdentity(profile: profile, region: region)
        }
    }

    func ssoLogin(_ provider: Provider) {
        let (profile, _) = resolvedAWS(for: provider)
        awsStatus[provider] = .checking
        let aws = awsAuth
        append(.info, "Running aws sso login\(profile.map { " --profile \($0)" } ?? "")…")
        Task {
            do {
                let result = try await aws.ssoLogin(profile: profile)
                if result.succeeded {
                    append(.info, "AWS SSO login finished.")
                } else {
                    append(.error, "AWS SSO login failed (exit \(result.exitCode)).")
                }
            } catch {
                append(.error, error.localizedDescription)
            }
            checkAWS(provider)
        }
    }

    func loadAWSProfiles() {
        let aws = awsAuth
        Task {
            do {
                awsProfiles = try await aws.listProfiles()
            } catch {
                append(.error, error.localizedDescription)
            }
            awsCLIPath = await aws.locateCLI()?.path
        }
    }

    /// Connection test: lists models in the region (control plane, no inference charges).
    func loadModels(_ provider: Provider) {
        let (profile, region) = resolvedAWS(for: provider)
        let aws = awsAuth
        Task {
            do {
                awsModels[provider] = try await aws.listOpenAIModels(profile: profile, region: region)
                append(.info, "Bedrock: \(awsModels[provider]?.count ?? 0) OpenAI models in \(region ?? "?").")
            } catch {
                awsModels[provider] = []
                append(.error, error.localizedDescription)
            }
        }
    }

    // MARK: Login item

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemService.setEnabled(enabled)
        } catch {
            append(.error, "Launch at login: \(error.localizedDescription)")
        }
        launchAtLogin = LoginItemService.isEnabled
    }

    // MARK: Log

    func append(_ level: LogEntry.Level, _ message: String) {
        log.append(LogEntry(level: level, message: message))
        if log.count > 300 { log.removeFirst(log.count - 300) }
        switch level {
        case .info: logger.info("\(message, privacy: .public)")
        case .warning: logger.warning("\(message, privacy: .public)")
        case .error: logger.error("\(message, privacy: .public)")
        }
    }
}
