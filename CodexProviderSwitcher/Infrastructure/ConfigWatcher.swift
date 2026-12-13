import Foundation

/// Watches config.toml for in-place writes and atomic replacements.
///
/// Uses a vnode dispatch source (re-armed when the file is renamed/deleted)
/// plus a low-frequency modification-date poll as a safety net.
public final class ConfigWatcher: @unchecked Sendable {
    private let url: URL
    private let queue = DispatchQueue(label: "CodexProviderSwitcher.ConfigWatcher")
    private let onChange: @Sendable () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var pollTimer: DispatchSourceTimer?
    private var debounce: DispatchWorkItem?
    private var lastModification: Date?

    public init(url: URL, onChange: @escaping @Sendable () -> Void) {
        self.url = url
        self.onChange = onChange
    }

    deinit {
        source?.cancel()
        pollTimer?.cancel()
    }

    public func start() {
        queue.async { [self] in
            lastModification = modificationDate()
            arm()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 5, repeating: 5)
            timer.setEventHandler { [weak self] in self?.poll() }
            timer.resume()
            pollTimer = timer
        }
    }

    public func stop() {
        queue.async { [self] in
            source?.cancel()
            source = nil
            pollTimer?.cancel()
            pollTimer = nil
        }
    }

    private func modificationDate() -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    private func arm() {
        source?.cancel()
        source = nil
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return } // File missing: the poll timer will re-arm.
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .attrib], queue: queue)
        src.setEventHandler { [weak self, weak src] in
            guard let self, let src else { return }
            let events = src.data
            if events.contains(.delete) || events.contains(.rename) {
                // Atomic replace: re-open the new inode shortly after.
                self.queue.asyncAfter(deadline: .now() + 0.2) { self.arm() }
            }
            self.scheduleNotify()
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    private func poll() {
        let current = modificationDate()
        if source == nil, current != nil { arm() }
        if current != lastModification { scheduleNotify() }
    }

    private func scheduleNotify() {
        debounce?.cancel()
        let item = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.lastModification = self.modificationDate()
            self.onChange()
        }
        debounce = item
        queue.asyncAfter(deadline: .now() + 0.3, execute: item)
    }
}
