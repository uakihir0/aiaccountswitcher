import CodexProviderSwitcherCore
import Foundation

// `cps` — command line front-end for the Codex Provider Switcher core.
// Shares settings, snapshots and backups with the menu bar app.

let usage = """
usage: cps <command> [options]

  status                      Show current provider, Codex app and auth state
  plan <provider> [--full]    Dry run: show the config.toml diff (or full result) for a switch
  switch <provider> [--yes] [--no-launch]
                              Quit Codex, update config.toml, relaunch Codex
  aws-check [<provider>]      Run `aws sts get-caller-identity` for the Bedrock profile
  aws-models [<provider>]     List OpenAI models in the profile's region (control plane)
  backups                     List config.toml backups
  restore <backup-id> [--yes] Restore a backup
  validate                    Parse config.toml and report syntax errors

providers: chatgpt | openai, runtime | amazon-bedrock-runtime, mantle | amazon-bedrock
"""

func parseProvider(_ s: String) -> Provider? {
    switch s.lowercased() {
    case "chatgpt", "openai", "gpt": return .openai
    case "runtime", "bedrock", "bedrock-runtime", "amazon-bedrock-runtime": return .bedrockRuntime
    case "mantle", "bedrock-mantle", "amazon-bedrock": return .bedrockMantle
    default: return nil
    }
}

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("error: \(message)\n".utf8))
    exit(1)
}

func ask(_ question: String) -> Bool {
    print("\(question) [y/N] ", terminator: "")
    return readLine()?.lowercased().hasPrefix("y") == true
}

let rawArgs = Array(CommandLine.arguments.dropFirst())
let yes = rawArgs.contains("--yes")
let noLaunch = rawArgs.contains("--no-launch")
let args = rawArgs.filter { !$0.hasPrefix("--") }
guard let command = args.first else { print(usage); exit(0) }

let settingsRepository = SettingsRepository()
var settings = settingsRepository.loadSettings()
if noLaunch { settings.relaunchPolicy = .never }
if yes { settings.confirmPolicy = .never }
let paths = CodexPaths.resolve(override: settings.codexHomePath)
let repository = CodexConfigRepository(paths: paths)
let backupManager = BackupManager()
let processManager = CodexProcessManager(appPathOverride: settings.codexAppPath)
let aws = AWSAuthService(cliPathOverride: settings.awsCLIPath)
let switcher = ConfigBasedProviderSwitcher(
    paths: paths,
    settingsRepository: settingsRepository,
    backupManager: backupManager,
    processManager: processManager,
    awsAuth: aws
)

@MainActor func providerArgument(default fallback: Provider? = nil) -> Provider {
    if args.count >= 2 {
        guard let p = parseProvider(args[1]) else { fail("unknown provider '\(args[1])'") }
        return p
    }
    if let fallback { return fallback }
    fail("missing provider\n\n\(usage)")
}

@MainActor func resolvedAWS(_ provider: Provider) -> (profile: String?, region: String?) {
    let profile = settingsRepository.loadProfiles().profile(for: provider)
    let state = (try? repository.load()).map(CodexConfigState.read)
    let existing = state?.aws[provider]
    let p = profile.awsProfile.flatMap { $0.isEmpty ? nil : $0 } ?? existing?.profile
    let r = profile.awsRegion.flatMap { $0.isEmpty ? nil : $0 } ?? existing?.region
    return (p, r)
}

let context = SwitchContext(
    settings: settings,
    progress: { state in
        if state != .idle { print("· \(state.label)") }
    },
    confirm: { running in
        running ? ask("Codex is running and will be quit (unsaved work / running tasks may be interrupted). Continue?") : true
    }
)

switch command {
case "status":
    print("CODEX_HOME   \(paths.home.path)")
    do {
        let snapshot = try repository.load()
        let state = CodexConfigState.read(snapshot)
        if let err = state.syntaxError { print("config.toml  SYNTAX ERROR: \(err)") }
        print("provider     \(state.provider.displayName)\(state.providerIsExplicit ? "" : " (implicit default)")")
        print("model        \(state.model ?? "(Codex default)")")
        print("effort       \(state.reasoningEffort ?? "(Codex default)")")
        for p in Provider.allCases where p.isBedrock {
            let a = state.aws[p]
            print("aws[\(p.rawValue)]  profile=\(a?.profile ?? "-") region=\(a?.region ?? "-")")
        }
        if !state.activeProfileOverrides.isEmpty {
            print("WARNING      active profile overrides: \(state.activeProfileOverrides.joined(separator: ", "))")
        }
    } catch {
        print("config.toml  \(error.localizedDescription)")
    }
    print("ChatGPT auth \(repository.chatGPTAuthState().label)")
    if let restriction = repository.managedPolicyRestriction() { print("POLICY       \(restriction)") }
    if let app = processManager.locate() {
        print("Codex app    \(app.name) \(app.version ?? "") [\(app.bundleIdentifier)] \(app.url.path) — \(processManager.isRunning(app) ? "running" : "not running")")
    } else {
        print("Codex app    not found")
    }
    print("AWS CLI      \(await aws.locateCLI()?.path ?? "not found")")
    let snapshots = settingsRepository.loadProfiles().snapshots
    print("remembered   \(snapshots.isEmpty ? "(none yet)" : snapshots.keys.sorted().joined(separator: ", "))")

case "plan":
    let provider = providerArgument()
    do {
        let plan = try await switcher.preview(to: settingsRepository.loadProfiles().profile(for: provider))
        print("\(plan.from.displayName) → \(plan.to.displayName)\(plan.usedSnapshot ? " (restoring remembered settings)" : " (first use defaults)")")
        print(rawArgs.contains("--full") ? plan.newText : LineDiff.render(plan.originalText, plan.newText))
        for w in plan.warnings { print("warning: \(w)") }
    } catch {
        fail(error.localizedDescription)
    }

case "switch":
    let provider = providerArgument()
    do {
        let outcome = try await switcher.switchProvider(to: settingsRepository.loadProfiles().profile(for: provider), context: context)
        print("✓ Switched \(outcome.from.displayName) → \(outcome.to.displayName) (backup \(outcome.backupID ?? "-"))")
        for w in outcome.warnings { print("note: \(w)") }
    } catch {
        fail(error.localizedDescription)
    }

case "aws-check":
    let provider = providerArgument(default: .bedrockRuntime)
    let (profile, region) = resolvedAWS(provider)
    print("profile=\(profile ?? "(default chain)") region=\(region ?? "-")")
    let status = await aws.checkIdentity(profile: profile, region: region)
    print(status.label)
    if !status.isAuthenticated { exit(2) }

case "aws-models":
    let provider = providerArgument(default: .bedrockRuntime)
    let (profile, region) = resolvedAWS(provider)
    do {
        let models = try await aws.listOpenAIModels(profile: profile, region: region)
        print(models.isEmpty ? "(no OpenAI models listed in \(region ?? "?"))" : models.joined(separator: "\n"))
    } catch {
        fail(error.localizedDescription)
    }

case "backups":
    for b in backupManager.list() {
        print("\(b.id)  \(b.provider)  \(b.reason)")
    }

case "restore":
    guard args.count >= 2 else { fail("missing backup id") }
    do {
        try await switcher.restore(backupID: args[1], context: context)
        print("✓ Restored \(args[1])")
    } catch {
        fail(error.localizedDescription)
    }

case "validate":
    do {
        let snapshot = try repository.load()
        _ = try TOMLDocument(snapshot.text)
        print("config.toml OK (\(snapshot.text.count) chars)")
    } catch {
        fail("\(error)")
    }

default:
    print(usage)
    exit(64)
}
