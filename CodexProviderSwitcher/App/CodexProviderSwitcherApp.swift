import SwiftUI

@main
struct CodexProviderSwitcherApp: App {
    @State private var appState: AppState

    init() {
        let state = AppState()
        _appState = State(initialValue: state)
        // Unit tests host the app; do not touch the real Codex config then.
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil {
            state.start()
        }
        // Development aid: show the menu bar panel in a regular window (for screenshots).
        if CommandLine.arguments.contains("--debug-panel-window") {
            DispatchQueue.main.async { Self.showDebugPanelWindow(state) }
        }
    }

    @MainActor
    private static func showDebugPanelWindow(_ state: AppState) {
        let host = NSHostingView(rootView: MenuBarView().environment(state))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize), styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        window.titlebarAppearsTransparent = true
        window.title = "Panel (debug)"
        window.contentView = host
        window.setFrameTopLeftPoint(NSPoint(x: 80, y: (NSScreen.main?.visibleFrame.maxY ?? 800) - 40))
        window.isReleasedWhenClosed = false
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(appState)
        } label: {
            MenuBarLabel(state: appState)
        }
        .menuBarExtraStyle(.window)

        Settings {
            SettingsView()
                .environment(appState)
        }
    }
}
