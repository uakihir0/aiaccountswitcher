import Foundation

/// Persists app settings / profiles as JSON in Application Support.
/// No AWS or ChatGPT credentials are ever stored here.
public struct SettingsRepository: Sendable {
    public let directory: URL

    public init(directory: URL = AppSupportPaths.directory()) {
        self.directory = directory
    }

    private var settingsURL: URL { directory.appendingPathComponent("settings.json") }
    private var profilesURL: URL { directory.appendingPathComponent("profiles.json") }
    private var transactionURL: URL { directory.appendingPathComponent("transaction.json") }

    public func loadSettings() -> AppSettings {
        load(AppSettings.self, from: settingsURL) ?? AppSettings()
    }

    public func save(_ settings: AppSettings) throws {
        try save(settings, to: settingsURL)
    }

    public func loadProfiles() -> ProfilesStore {
        guard var store = load(ProfilesStore.self, from: profilesURL) else { return ProfilesStore() }
        for p in Provider.allCases where !store.profiles.contains(where: { $0.provider == p }) {
            store.profiles.append(ProviderProfile(provider: p))
        }
        return store
    }

    public func save(_ profiles: ProfilesStore) throws {
        try save(profiles, to: profilesURL)
    }

    public func loadTransaction() -> SwitchTransaction? {
        load(SwitchTransaction.self, from: transactionURL)
    }

    public func save(_ transaction: SwitchTransaction) throws {
        try save(transaction, to: transactionURL)
    }

    public func clearTransaction() {
        try? FileManager.default.removeItem(at: transactionURL)
    }

    private func load<T: Decodable>(_ type: T.Type, from url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, to url: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try AtomicFileWriter.write(try encoder.encode(value), to: url, defaultMode: 0o600)
    }
}
