import Foundation

/// Read-only inspection of `$CODEX_HOME/.env`.
public struct CodexEnvironmentManager: Sendable {
    public let paths: CodexPaths

    public init(paths: CodexPaths) {
        self.paths = paths
    }

    public static let awsKeys = ["AWS_PROFILE", "AWS_REGION", "AWS_DEFAULT_REGION", "AWS_BEARER_TOKEN_BEDROCK"]

    /// Parses KEY=VALUE lines (with optional `export`, quotes and comments).
    public static func parse(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        for rawLine in text.split(whereSeparator: \.isNewline) {
            var line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("export ") { line = String(line.dropFirst(7)).trimmingCharacters(in: .whitespaces) }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = line[..<eq].trimmingCharacters(in: .whitespaces)
            var value = line[line.index(after: eq)...].trimmingCharacters(in: .whitespaces)
            if value.count >= 2, let f = value.first, f == "\"" || f == "'", value.last == f {
                value = String(value.dropFirst().dropLast())
            } else if let hash = value.range(of: " #") {
                value = value[..<hash.lowerBound].trimmingCharacters(in: .whitespaces)
            }
            if !key.isEmpty { result[key] = value }
        }
        return result
    }

    public func load() -> [String: String] {
        guard let text = try? String(contentsOf: paths.env, encoding: .utf8) else { return [:] }
        return Self.parse(text)
    }

    /// Warnings relevant to switching to `provider`. Values are never included.
    public func warnings(for provider: Provider, profile: ProviderProfile) -> [String] {
        let env = load()
        var warnings: [String] = []
        if provider.isBedrock {
            if env["AWS_BEARER_TOKEN_BEDROCK"]?.isEmpty == false {
                warnings.append("~/.codex/.env defines AWS_BEARER_TOKEN_BEDROCK. A Bedrock API key takes precedence over the AWS profile.")
            }
            if let envProfile = env["AWS_PROFILE"], let p = profile.awsProfile, !p.isEmpty, envProfile != p {
                warnings.append(".env sets AWS_PROFILE=\(envProfile), which differs from the selected profile \(p).")
            }
        } else if env["OPENAI_API_KEY"]?.isEmpty == false {
            warnings.append("~/.codex/.env defines OPENAI_API_KEY; Codex may bill the API key instead of the ChatGPT subscription.")
        }
        return warnings
    }
}
