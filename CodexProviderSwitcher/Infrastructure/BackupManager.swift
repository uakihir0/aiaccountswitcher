import Foundation

public struct BackupMetadata: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var createdAt: Date
    public var reason: String
    public var sourcePath: String
    public var provider: String
    public var hash: String
}

/// Stores timestamped copies of config.toml with restrictive permissions.
public struct BackupManager: Sendable {
    public let directory: URL
    public let retention: Int

    public init(directory: URL = AppSupportPaths.directory().appendingPathComponent("backups", isDirectory: true), retention: Int = 20) {
        self.directory = directory
        self.retention = retention
    }

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd'T'HHmmss.SSS'Z'"
        return f
    }()

    @discardableResult
    public func backup(_ snapshot: CodexConfigSnapshot, sourcePath: String, provider: String, reason: String) throws -> BackupMetadata {
        let fm = FileManager.default
        let now = Date()
        var id = Self.formatter.string(from: now)
        var folder = directory.appendingPathComponent(id, isDirectory: true)
        var n = 1
        while fm.fileExists(atPath: folder.path) {
            id = Self.formatter.string(from: now) + "-\(n)"
            folder = directory.appendingPathComponent(id, isDirectory: true)
            n += 1
        }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fm.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let meta = BackupMetadata(id: id, createdAt: now, reason: reason, sourcePath: sourcePath, provider: provider, hash: snapshot.hash)
        // config.toml may contain MCP secrets → 0600.
        try AtomicFileWriter.write(Data(snapshot.text.utf8), to: folder.appendingPathComponent("config.toml"), defaultMode: 0o600)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try AtomicFileWriter.write(try encoder.encode(meta), to: folder.appendingPathComponent("metadata.json"), defaultMode: 0o600)
        prune()
        return meta
    }

    public func list() -> [BackupMetadata] {
        let fm = FileManager.default
        guard let folders = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return folders.compactMap { folder in
            guard let data = try? Data(contentsOf: folder.appendingPathComponent("metadata.json")) else { return nil }
            return try? decoder.decode(BackupMetadata.self, from: data)
        }
        .sorted { ($0.createdAt, $0.id) > ($1.createdAt, $1.id) }
    }

    public func url(for id: String) -> URL {
        directory.appendingPathComponent(id, isDirectory: true).appendingPathComponent("config.toml")
    }

    public func content(of id: String) throws -> String {
        let url = url(for: id)
        guard FileManager.default.fileExists(atPath: url.path) else { throw SwitcherError.backupNotFound(id) }
        return try String(contentsOf: url, encoding: .utf8)
    }

    public func prune() {
        let all = list()
        guard all.count > retention else { return }
        for meta in all.dropFirst(retention) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(meta.id, isDirectory: true))
        }
    }
}
