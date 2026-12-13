import Foundation

public enum AuthenticationStatus: Equatable, Sendable {
    case unknown
    case checking
    case authenticated(detail: String)
    case expired(String)
    case failed(String)
    case unavailable(String)

    public var isAuthenticated: Bool {
        if case .authenticated = self { return true }
        return false
    }

    public var label: String {
        switch self {
        case .unknown: return "Not checked"
        case .checking: return "Checking…"
        case .authenticated(let detail): return "Authenticated — \(detail)"
        case .expired(let message): return "Expired — \(message)"
        case .failed(let message): return "Failed — \(message)"
        case .unavailable(let message): return message
        }
    }
}

/// What we can tell about the ChatGPT login without touching credentials.
public enum ChatGPTAuthState: Equatable, Sendable {
    case chatGPT
    case apiKey
    case notLoggedIn
    /// auth.json missing but credentials may live in the keychain.
    case unknown(String)

    public var label: String {
        switch self {
        case .chatGPT: return "Signed in with ChatGPT"
        case .apiKey: return "Using an OpenAI API key (not a subscription)"
        case .notLoggedIn: return "Not signed in"
        case .unknown(let reason): return "Unknown — \(reason)"
        }
    }
}
