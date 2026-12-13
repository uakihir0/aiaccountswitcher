import Foundation

public enum SwitcherError: Error, Equatable, Sendable, LocalizedError {
    case switchInProgress
    case cancelled
    case configSyntax(String)
    case configEdit(String)
    case configConflict
    case configWriteFailed(String)
    case unsupportedConfiguration(String)
    case managedPolicy(String)
    case invalidProfile(String)
    case awsCLINotFound
    case awsAuthenticationFailed(String)
    case codexNotInstalled
    case codexQuitFailed
    case codexLaunchFailed(String, rolledBack: Bool)
    case backupFailed(String)
    case backupNotFound(String)

    public var errorDescription: String? {
        switch self {
        case .switchInProgress:
            return "Another switch is already in progress."
        case .cancelled:
            return "Switch cancelled."
        case .configSyntax(let message):
            return "config.toml has a syntax error, nothing was changed. \(message)"
        case .configEdit(let message):
            return "config.toml could not be edited safely, nothing was changed. \(message)"
        case .configConflict:
            return "config.toml was modified by another process during the switch. Aborted without changes."
        case .configWriteFailed(let message):
            return "Failed to write config.toml (the original file is kept): \(message)"
        case .unsupportedConfiguration(let message):
            return message
        case .managedPolicy(let message):
            return "Blocked by a managed Codex policy: \(message)"
        case .invalidProfile(let message):
            return message
        case .awsCLINotFound:
            return "AWS CLI was not found. Install it (e.g. `brew install awscli`) or set its path in Settings › Amazon Bedrock."
        case .awsAuthenticationFailed(let message):
            return "AWS authentication failed: \(message). Run AWS SSO Login and try again."
        case .codexNotInstalled:
            return "The Codex app was not found. Set its location in Settings › General."
        case .codexQuitFailed:
            return "Codex did not quit. The switch was aborted and config.toml is unchanged. Quit Codex manually and retry."
        case .codexLaunchFailed(let message, let rolledBack):
            return "Codex failed to launch: \(message)." + (rolledBack ? " config.toml was rolled back." : "")
        case .backupFailed(let message):
            return "Backup failed, nothing was changed: \(message)"
        case .backupNotFound(let id):
            return "Backup \(id) was not found."
        }
    }
}
