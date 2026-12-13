import Foundation

public enum AtomicFileWriter {
    /// Writes `data` next to the destination and renames it into place.
    /// Symlinks are resolved so the link itself is preserved, and the existing
    /// POSIX permissions are kept (`defaultMode` for new files).
    public static func write(_ data: Data, to url: URL, defaultMode: mode_t = 0o600) throws {
        let target = url.resolvingSymlinksInPath()
        let directory = target.deletingLastPathComponent()
        let fm = FileManager.default

        var mode = defaultMode
        if let attrs = try? fm.attributesOfItem(atPath: target.path),
           let perms = attrs[.posixPermissions] as? NSNumber {
            mode = mode_t(perms.uint16Value)
        }

        let temp = directory.appendingPathComponent(".\(target.lastPathComponent).cps-\(UUID().uuidString).tmp")
        let fd = open(temp.path, O_WRONLY | O_CREAT | O_EXCL, mode)
        guard fd >= 0 else { throw posixError("open") }
        var success = false
        defer {
            if !success { unlink(temp.path) }
        }
        do {
            try data.withUnsafeBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let n = Darwin.write(fd, buffer.baseAddress! + offset, buffer.count - offset)
                    if n < 0 {
                        if errno == EINTR { continue }
                        throw posixError("write")
                    }
                    offset += n
                }
            }
            guard fchmod(fd, mode) == 0 else { throw posixError("fchmod") }
            guard fsync(fd) == 0 else { throw posixError("fsync") }
        } catch {
            close(fd)
            throw error
        }
        close(fd)
        guard rename(temp.path, target.path) == 0 else { throw posixError("rename") }
        success = true
    }

    private static func posixError(_ op: String) -> NSError {
        let code = errno
        return NSError(domain: NSPOSIXErrorDomain, code: Int(code), userInfo: [
            NSLocalizedDescriptionKey: "\(op) failed: \(String(cString: strerror(code)))",
        ])
    }
}
