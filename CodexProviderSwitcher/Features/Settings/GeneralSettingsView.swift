import AppKit
import CodexProviderSwitcherCore
import SwiftUI

struct GeneralSettingsView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state
        Form {
            Section {
                Toggle("Launch at login", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.setLaunchAtLogin($0) }
                ))
                Toggle("Show provider name in the menu bar", isOn: $state.settings.showProviderNameInMenuBar)
                Toggle("Notifications", isOn: $state.settings.notificationsEnabled)
            }
            Section("Switching") {
                Picker("After switching", selection: $state.settings.relaunchPolicy) {
                    ForEach(RelaunchPolicy.allCases) { Text($0.label).tag($0) }
                }
                Picker("Confirmation", selection: $state.settings.confirmPolicy) {
                    ForEach(ConfirmPolicy.allCases) { Text($0.label).tag($0) }
                }
                Stepper("Wait for Codex to quit: \(Int(state.settings.quitTimeoutSeconds)) s",
                        value: $state.settings.quitTimeoutSeconds, in: 5...120, step: 5)
                Text("Codex is only ever asked to quit normally. If it does not quit in time, the switch is aborted and config.toml is left unchanged.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Codex") {
                LabeledContent("Detected app") {
                    if let app = state.codexApp {
                        Text("\(app.name) \(app.version ?? "") — \(app.bundleIdentifier)")
                            .textSelection(.enabled)
                    } else {
                        Text("Not found").foregroundStyle(.red)
                    }
                }
                PathField(title: "Codex app", placeholder: "Auto-detect (com.openai.codex)", path: $state.settings.codexAppPath, chooseDirectories: false, allowedExtension: "app")
                PathField(title: "CODEX_HOME", placeholder: state.paths.home.path, path: $state.settings.codexHomePath, chooseDirectories: true)
            }
        }
        .formStyle(.grouped)
    }
}

struct PathField: View {
    let title: String
    let placeholder: String
    @Binding var path: String?
    var chooseDirectories: Bool
    var allowedExtension: String?

    var body: some View {
        LabeledContent(title) {
            HStack {
                TextField(placeholder, text: Binding(
                    get: { path ?? "" },
                    set: { path = $0.isEmpty ? nil : $0 }
                ))
                .textFieldStyle(.roundedBorder)
                Button("Choose…") { choose() }
                if path != nil {
                    Button("Reset") { path = nil }
                }
            }
        }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = chooseDirectories || allowedExtension == "app"
        panel.canChooseFiles = !chooseDirectories
        panel.treatsFilePackagesAsDirectories = false
        panel.allowsMultipleSelection = false
        if allowedExtension == "app" {
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.allowedContentTypes = [.application]
        }
        if panel.runModal() == .OK, let url = panel.url {
            path = url.path
        }
    }
}
