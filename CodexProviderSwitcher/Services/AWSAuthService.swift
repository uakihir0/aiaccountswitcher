import Foundation
import OSLog

/// AWS authentication via the user's existing AWS CLI configuration.
/// Never stores or logs credentials; never writes to ~/.aws.
public struct AWSAuthService: Sendable {
    public var cliPathOverride: String?

    private static let logger = Logger(subsystem: "CodexProviderSwitcher", category: "AWS")

    public init(cliPathOverride: String? = nil) {
        self.cliPathOverride = cliPathOverride
    }

    public static var candidatePaths: [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            "/opt/homebrew/bin/aws",
            "/usr/local/bin/aws",
            "/usr/bin/aws",
            "\(home)/.local/bin/aws",
            "\(home)/.local/share/mise/shims/aws",
            "\(home)/.asdf/shims/aws",
            "\(home)/.nix-profile/bin/aws",
        ]
    }

    /// Finds the AWS CLI: explicit path → well-known locations → login-shell lookup.
    public func locateCLI() async -> URL? {
        let fm = FileManager.default
        if let override = cliPathOverride.nonEmpty {
            let path = (override as NSString).expandingTildeInPath
            return fm.isExecutableFile(atPath: path) ? URL(fileURLWithPath: path) : nil
        }
        for path in Self.candidatePaths where fm.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        // GUI apps do not inherit the terminal PATH; ask the login shell once.
        // The command string is constant (no user input is interpolated).
        let shell = ProcessInfo.processInfo.environment["SHELL"].flatMap { fm.isExecutableFile(atPath: $0) ? $0 : nil } ?? "/bin/zsh"
        if let result = try? await ProcessRunner.run(URL(fileURLWithPath: shell), arguments: ["-l", "-c", "command -v aws"], timeout: 8),
           result.succeeded,
           let line = result.stdout.split(whereSeparator: \.isNewline).map(String.init).last(where: { $0.hasPrefix("/") }),
           fm.isExecutableFile(atPath: line) {
            return URL(fileURLWithPath: line)
        }
        return nil
    }

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extra = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = [env["PATH"], extra].compactMap { $0 }.joined(separator: ":")
        env["AWS_PAGER"] = ""
        return env
    }

    private func run(_ args: [String], timeout: TimeInterval = 30) async throws -> ProcessResult {
        guard let cli = await locateCLI() else { throw SwitcherError.awsCLINotFound }
        return try await ProcessRunner.run(cli, arguments: args, environment: Self.environment, timeout: timeout)
    }

    private static func scoped(_ args: [String], profile: String?, region: String?) -> [String] {
        var out = args
        if let profile = profile.nonEmpty { out += ["--profile", profile] }
        if let region = region.nonEmpty { out += ["--region", region] }
        return out
    }

    public func listProfiles() async throws -> [String] {
        let result = try await run(["configure", "list-profiles"], timeout: 15)
        guard result.succeeded else { throw SwitcherError.awsAuthenticationFailed(Self.summarize(result)) }
        return result.stdout.split(whereSeparator: \.isNewline).map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// `aws sts get-caller-identity` — validates credentials only, not Bedrock access.
    public func checkIdentity(profile: String?, region: String?) async -> AuthenticationStatus {
        do {
            let result = try await run(Self.scoped(["sts", "get-caller-identity", "--output", "json"], profile: profile, region: region), timeout: 30)
            if result.succeeded {
                let json = (try? JSONSerialization.jsonObject(with: Data(result.stdout.utf8))) as? [String: Any]
                let account = json?["Account"] as? String ?? "?"
                let arn = json?["Arn"] as? String ?? ""
                return .authenticated(detail: "account \(account)" + (arn.isEmpty ? "" : " (\(arn))"))
            }
            let summary = Self.summarize(result)
            Self.logger.info("STS check failed (exit \(result.exitCode))")
            if Self.looksExpired(result.stderr) { return .expired(summary) }
            return .failed(summary)
        } catch SwitcherError.awsCLINotFound {
            return .unavailable("AWS CLI not found")
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    /// Runs `aws sso login`; the CLI opens the browser itself.
    public func ssoLogin(profile: String?) async throws -> ProcessResult {
        try await run(Self.scoped(["sso", "login"], profile: profile, region: nil), timeout: 300)
    }

    /// Lists OpenAI models visible to the account in `region` (control plane; not billed).
    public func listOpenAIModels(profile: String?, region: String?) async throws -> [String] {
        let result = try await run(Self.scoped([
            "bedrock", "list-foundation-models", "--by-provider", "openai",
            "--query", "modelSummaries[].modelId", "--output", "json",
        ], profile: profile, region: region), timeout: 45)
        guard result.succeeded else { throw SwitcherError.awsAuthenticationFailed(Self.summarize(result)) }
        let ids = (try? JSONSerialization.jsonObject(with: Data(result.stdout.utf8))) as? [String] ?? []
        return ids.sorted()
    }

    static func looksExpired(_ stderr: String) -> Bool {
        let s = stderr.lowercased()
        return s.contains("expired") || s.contains("sso session") || s.contains("token has expired") || s.contains("refresh failed") || s.contains("aws sso login")
    }

    static func summarize(_ result: ProcessResult) -> String {
        if result.timedOut { return "timed out" }
        let text = (result.stderr.isEmpty ? result.stdout : result.stderr).trimmingCharacters(in: .whitespacesAndNewlines)
        let line = text.split(whereSeparator: \.isNewline).map(String.init).last(where: { !$0.isEmpty }) ?? "exit code \(result.exitCode)"
        return String(line.prefix(300))
    }
}
