import AppKit
import SwiftUI

/// Renders views through an offscreen window (never shown) so that AppKit-backed
/// controls draw exactly as in the app. Used only via `--render-ui`.
@MainActor
enum DebugRenderer {
    static func renderAll(_ state: AppState, to directory: URL) {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let views: [(String, AnyView, NSSize?)] = [
            ("panel", AnyView(MenuBarView()), nil),
            ("settings-general", AnyView(GeneralSettingsView()), SettingsView.size),
            ("settings-chatgpt", AnyView(ChatGPTSettingsView()), SettingsView.size),
            ("settings-bedrock", AnyView(BedrockSettingsView()), SettingsView.size),
            ("settings-advanced", AnyView(AdvancedSettingsView()), SettingsView.size),
        ]
        for (name, view, size) in views {
            for appearance in [NSAppearance.Name.aqua, .darkAqua] {
                let suffix = appearance == .darkAqua ? "-dark" : ""
                render(view.environment(state), size: size, appearance: appearance, to: directory.appendingPathComponent("\(name)\(suffix).png"))
            }
        }
    }

    private static func render(_ view: some View, size: NSSize?, appearance: NSAppearance.Name, to url: URL) {
        let host = NSHostingView(rootView: view)
        let frameSize = size ?? host.fittingSize
        let window = NSWindow(contentRect: NSRect(origin: NSPoint(x: -10_000, y: -10_000), size: frameSize), styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.backgroundColor = .windowBackgroundColor
        window.contentView = host
        host.frame = NSRect(origin: .zero, size: frameSize)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.close()
    }
}
