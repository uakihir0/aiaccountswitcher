import Foundation
import Testing
@testable import CodexProviderSwitcherCore

@Suite("Provider switch planning")
struct ProviderManagerTests {
    static let bedrockConfig = """
    # model = "openai.gpt-6-luna"
    # model_provider = "amazon-bedrock"

    model = "global.openai.gpt-6-luna"
    model_provider = "amazon-bedrock-runtime"

    notify = ["/path/to/notifier", "turn-ended"]
    model_reasoning_effort = "xhigh"

    [model_providers.amazon-bedrock.aws]
    profile = "dev"
    region = "us-east-1"

    [model_providers.amazon-bedrock-runtime.aws]
    profile = "dev"
    region = "ap-northeast-1"

    [mcp_servers.node_repl]
    command = "/Applications/Codex.app/Contents/Resources/node_repl"

    [plugins."browser@openai-bundled"]
    enabled = true

    """

    private func plan(_ text: String, to provider: Provider, store: ProfilesStore = ProfilesStore(), profile: ProviderProfile? = nil) throws -> SwitchPlan {
        try ProviderManager.plan(
            config: CodexConfigSnapshot(exists: true, text: text),
            target: profile ?? store.profile(for: provider),
            store: store
        )
    }

    @Test func bedrockToChatGPTFirstTimeRemovesProviderSpecificKeys() throws {
        let p = try plan(Self.bedrockConfig, to: .openai)
        #expect(p.from == .known(.bedrockRuntime))
        #expect(p.capturedSnapshot.values == [
            "model": "\"global.openai.gpt-6-luna\"",
            "model_reasoning_effort": "\"xhigh\"",
        ])
        #expect(p.newText == """
        # model = "openai.gpt-6-luna"
        # model_provider = "amazon-bedrock"

        model_provider = "openai"

        notify = ["/path/to/notifier", "turn-ended"]

        [model_providers.amazon-bedrock.aws]
        profile = "dev"
        region = "us-east-1"

        [model_providers.amazon-bedrock-runtime.aws]
        profile = "dev"
        region = "ap-northeast-1"

        [mcp_servers.node_repl]
        command = "/Applications/Codex.app/Contents/Resources/node_repl"

        [plugins."browser@openai-bundled"]
        enabled = true

        """)
    }

    @Test func roundTripRestoresOriginalConfig() throws {
        var store = ProfilesStore()
        let toChatGPT = try plan(Self.bedrockConfig, to: .openai, store: store)
        store.snapshots[toChatGPT.from.rawID] = toChatGPT.capturedSnapshot

        // Codex (or the user) sets a ChatGPT model while on the subscription.
        var editor = try TOMLEditor(text: toChatGPT.newText)
        try editor.set(["model"], string: "gpt-5.5")

        let back = try plan(editor.text, to: .bedrockRuntime, store: store)
        store.snapshots[back.from.rawID] = back.capturedSnapshot
        #expect(back.usedSnapshot)
        #expect(try TOMLDocument(back.newText).root == TOMLDocument(Self.bedrockConfig).root)
        #expect(store.snapshots["openai"]?.values == ["model": "\"gpt-5.5\""])

        let again = try plan(back.newText, to: .openai, store: store)
        #expect(try TOMLDocument(again.newText).value(at: ["model"]) == .string("gpt-5.5"))
        #expect(try TOMLDocument(again.newText).value(at: ["model_reasoning_effort"]) == nil)
    }

    @Test func firstSwitchToBedrockDisablesWebSearchAndWritesAWSSettings() throws {
        let chatgpt = "model = \"gpt-5.5\"\n\n[features]\njs_repl = false\nfast_mode = true\n"
        var store = ProfilesStore()
        var profile = store.profile(for: .bedrockRuntime)
        profile.awsProfile = "prod"
        profile.awsRegion = "us-west-2"
        profile.model = .set("global.openai.gpt-6-sol")
        store.update(profile)

        let p = try plan(chatgpt, to: .bedrockRuntime, store: store, profile: profile)
        let doc = try TOMLDocument(p.newText)
        #expect(doc.value(at: ["model_provider"]) == .string("amazon-bedrock-runtime"))
        #expect(doc.value(at: ["model"]) == .string("global.openai.gpt-6-sol"))
        #expect(doc.value(at: ["web_search"]) == .string("disabled"))
        #expect(doc.value(at: ["features", "fast_mode"]) == nil)
        #expect(doc.value(at: ["features", "js_repl"]) == .boolean(false))
        #expect(doc.value(at: ManagedKeys.awsPath(.bedrockRuntime, "profile")) == .string("prod"))
        #expect(doc.value(at: ManagedKeys.awsPath(.bedrockRuntime, "region")) == .string("us-west-2"))
        #expect(p.awsProfile == "prod")
        #expect(p.capturedSnapshot.values == ["model": "\"gpt-5.5\"", "features.fast_mode": "true"])
    }

    @Test func bedrockWithoutRegionIsRejected() throws {
        #expect(throws: SwitcherError.self) {
            try plan("model = \"gpt-5.5\"\n", to: .bedrockMantle)
        }
    }

    @Test func activeCodexProfileOverridingProviderIsRejected() throws {
        let text = "profile = \"work\"\n\n[profiles.work]\nmodel_provider = \"openai\"\n"
        #expect(throws: SwitcherError.self) { try plan(text, to: .bedrockRuntime) }
    }

    @Test func invalidTOMLIsRejectedWithoutChanges() throws {
        #expect(throws: SwitcherError.self) { try plan("model = \n", to: .openai) }
    }

    @Test func switchingToCurrentProviderOnlyAppliesOverrides() throws {
        let p = try plan(Self.bedrockConfig, to: .bedrockRuntime)
        #expect(!p.hasChanges)

        var profile = ProviderProfile(provider: .bedrockRuntime)
        profile.reasoningEffort = .remove
        let q = try plan(Self.bedrockConfig, to: .bedrockRuntime, profile: profile)
        #expect(try TOMLDocument(q.newText).value(at: ["model_reasoning_effort"]) == nil)
        #expect(try TOMLDocument(q.newText).value(at: ["model"]) == .string("global.openai.gpt-6-luna"))
    }

    @Test func unknownProviderIsRememberedUnderItsOwnID() throws {
        let p = try plan("model_provider = \"my-proxy\"\nmodel = \"x\"\n", to: .openai)
        #expect(p.from == .unknown("my-proxy"))
        #expect(p.capturedSnapshot.values == ["model": "\"x\""])
    }

    @Test func missingProviderMeansOpenAI() throws {
        let state = CodexConfigState.read(CodexConfigSnapshot(exists: true, text: "model = \"gpt-5.5\"\n"))
        #expect(state.provider == .known(.openai))
        #expect(!state.providerIsExplicit)
    }
}

@Suite("Persistence")
struct PersistenceTests {
    private func tempDir() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cps-tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    @Test func atomicWritePreservesPermissionsAndSymlinks() throws {
        let dir = try tempDir()
        let real = dir.appendingPathComponent("real.toml")
        let link = dir.appendingPathComponent("config.toml")
        try "a = 1\n".write(to: real, atomically: false, encoding: .utf8)
        chmod(real.path, 0o640)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: real)

        try AtomicFileWriter.write(Data("a = 2\n".utf8), to: link)

        #expect(try String(contentsOf: real, encoding: .utf8) == "a = 2\n")
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == real.path)
        let perms = try FileManager.default.attributesOfItem(atPath: real.path)[.posixPermissions] as? NSNumber
        #expect(perms?.intValue == 0o640)
    }

    @Test func repositoryDetectsConflicts() throws {
        let dir = try tempDir()
        let repo = CodexConfigRepository(paths: CodexPaths(home: dir))
        try "a = 1\n".write(to: repo.paths.config, atomically: true, encoding: .utf8)
        let snapshot = try repo.load()
        try "a = 3\n".write(to: repo.paths.config, atomically: true, encoding: .utf8)
        #expect(throws: SwitcherError.configConflict) { try repo.write("a = 2\n", expectedHash: snapshot.hash) }
        #expect(try String(contentsOf: repo.paths.config, encoding: .utf8) == "a = 3\n")
        #expect(throws: SwitcherError.self) { try repo.write("a = \n", expectedHash: nil) }
    }

    @Test func backupsArePrunedAndPrivate() throws {
        let dir = try tempDir()
        let manager = BackupManager(directory: dir.appendingPathComponent("backups"), retention: 3)
        for i in 0..<5 {
            try manager.backup(CodexConfigSnapshot(exists: true, text: "a = \(i)\n"), sourcePath: "/x", provider: "openai", reason: "test")
        }
        let list = manager.list()
        #expect(list.count == 3)
        #expect(try manager.content(of: list[0].id) == "a = 4\n")
        let perms = try FileManager.default.attributesOfItem(atPath: manager.url(for: list[0].id).path)[.posixPermissions] as? NSNumber
        #expect(perms?.intValue == 0o600)
    }

    @Test func settingsDecodeToleratesMissingKeys() throws {
        let settings = try JSONDecoder().decode(AppSettings.self, from: Data(#"{"notificationsEnabled": false}"#.utf8))
        #expect(settings.notificationsEnabled == false)
        #expect(settings.relaunchPolicy == .ifWasRunning)
    }

    @Test func envParsingAndWarnings() throws {
        let env = CodexEnvironmentManager.parse("""
        # comment
        export AWS_PROFILE="dev"
        AWS_BEARER_TOKEN_BEDROCK=abc # trailing
        EMPTY=
        """)
        #expect(env == ["AWS_PROFILE": "dev", "AWS_BEARER_TOKEN_BEDROCK": "abc", "EMPTY": ""])
    }

    @Test func chatGPTAuthStateReadsOnlyMode() throws {
        let dir = try tempDir()
        let repo = CodexConfigRepository(paths: CodexPaths(home: dir))
        #expect(repo.chatGPTAuthState() != .chatGPT)
        try #"{"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{}}"#.write(to: repo.paths.auth, atomically: true, encoding: .utf8)
        #expect(repo.chatGPTAuthState() == .chatGPT)
    }

    @Test func lineDiffRendersChanges() {
        let rendered = LineDiff.render("a\nb\nc\n", "a\nB\nc\n", context: 0)
        #expect(rendered == "- b\n+ B")
    }
}
