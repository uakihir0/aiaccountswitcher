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
        // Development aid: render the UI offscreen to PNG files and quit.
        //   "…/Contents/MacOS/Codex Provider Switcher" --render-ui /tmp/ui
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--render-ui"), i + 1 < args.count {
            let directory = URL(fileURLWithPath: args[i + 1], isDirectory: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                DebugRenderer.renderAll(state, to: directory)
                NSApp.terminate(nil)
            }
        }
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
