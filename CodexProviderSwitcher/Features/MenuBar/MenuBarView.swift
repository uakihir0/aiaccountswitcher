import CodexProviderSwitcherCore
import SwiftUI

/// Window-style menu bar panel with a calm, native-menu look.
struct MenuBarView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            PanelDivider()

            ForEach(Provider.allCases) { ProviderCard(provider: $0) }

            if !notices.isEmpty {
                PanelDivider()
                ForEach(notices.indices, id: \.self) { notices[$0] }
            }

            PanelDivider()
            actions

            PanelDivider()
            SettingsLink {
                MenuRow(title: "Settings…", symbol: "gearshape", shortcut: "⌘,")
            }
            .buttonStyle(.plain)
            .keyboardShortcut(",")
            MenuButton(title: "Quit", symbol: "power", shortcut: "⌘Q") { NSApp.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(6)
        .frame(width: 320)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear {
            state.refresh()
            state.checkAWSIfNeeded()
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Codex Provider Switcher")
                .font(.system(size: 13, weight: .semibold))
            HStack(spacing: 5) {
                Circle()
                    .fill(codexStatusColor)
                    .frame(width: 6, height: 6)
                Text(codexStatusText)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 4)
        .padding(.bottom, 2)
    }

    private var codexStatusColor: Color {
        if state.codexApp == nil { return .red }
        if state.restartPending { return .orange }
        return state.codexRunning ? .green : Color.secondary.opacity(0.5)
    }

    private var codexStatusText: String {
        guard state.codexApp != nil else { return "Codex app not found" }
        if state.restartPending { return "Codex running · restart to apply" }
        let status = state.codexRunning ? "Codex running" : "Codex not running"
        if let effort = state.configState?.reasoningEffort { return "\(status) · effort \(effort)" }
        return status
    }

    // MARK: Notices

    private var notices: [Notice] {
        var list: [Notice] = []
        if state.switchState.isBusy && state.switchingTarget == nil {
            list.append(Notice(kind: .progress, message: state.switchState.label))
        }
        if case .unknown(let id) = state.currentProvider {
            list.append(Notice(kind: .warning, message: "Unmanaged provider “\(id)” in config.toml. Its settings are kept when you switch."))
        }
        if state.restartPending && !state.switchState.isBusy {
            list.append(Notice(kind: .info, message: "Codex is still using the previous provider.", actions: [("Restart Codex", { state.restartCodex() })]))
        }
        if let error = state.lastError {
            list.append(Notice(kind: .error, message: error, onDismiss: { state.dismissError() }))
        }
        if let error = state.configError {
            list.append(Notice(kind: .error, message: error))
        }
        if let restriction = state.policyRestriction {
            list.append(Notice(kind: .error, message: "Managed policy: \(restriction)"))
        }
        if let overrides = state.configState?.activeProfileOverrides, !overrides.isEmpty {
            list.append(Notice(kind: .warning, message: "Active Codex profile overrides \(overrides.joined(separator: ", "))."))
        }
        if let tx = state.pendingTransaction {
            list.append(Notice(kind: .warning, message: "A switch to \(tx.target) was interrupted.", actions: [
                ("Restore Backup", { state.recoverPendingTransaction() }),
                ("Keep Current", { state.dismissPendingTransaction() }),
            ]))
        }
        for warning in state.envWarnings {
            list.append(Notice(kind: .warning, message: warning))
        }
        return list
    }

    // MARK: Actions

    @ViewBuilder
    private var actions: some View {
        let bedrock = state.currentProvider?.provider.flatMap { $0.isBedrock ? $0 : nil } ?? .bedrockRuntime
        MenuButton(title: "Restart Codex", symbol: "arrow.clockwise") { state.restartCodex() }
            .disabled(state.codexApp == nil || state.switchState.isBusy)
        MenuButton(title: "Open Codex", symbol: "macwindow") { state.openCodex() }
            .disabled(state.codexApp == nil)
        MenuButton(title: "AWS SSO Login", symbol: "key") {
            state.ssoLogin(bedrock)
        }
        .help("aws sso login for \(bedrock.displayName)")
    }
}
