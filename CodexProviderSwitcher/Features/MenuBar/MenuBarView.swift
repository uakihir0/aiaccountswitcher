import CodexProviderSwitcherCore
import SwiftUI

/// Window-style menu bar panel.
struct MenuBarView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 12) {
            header
            VStack(spacing: 4) {
                SectionLabel("Provider")
                ForEach(Provider.allCases) { ProviderCard(provider: $0) }
                if case .unknown(let id) = state.currentProvider {
                    Banner(kind: .warning, message: "config.toml uses an unmanaged provider “\(id)”. Its settings are kept when you switch.")
                }
            }
            if hasBanners { banners }
            actions
            Divider().padding(.horizontal, -12)
            footer
        }
        .padding(12)
        .frame(width: 350)
        .onAppear {
            state.refresh()
            state.checkAWSIfNeeded()
        }
    }

    // MARK: Header

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(LinearGradient(colors: [.indigo, .purple], startPoint: .topLeading, endPoint: .bottomTrailing))
                Image(systemName: "arrow.triangle.swap")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 34, height: 34)
            VStack(alignment: .leading, spacing: 2) {
                Text("Codex Provider Switcher")
                    .font(.system(size: 13, weight: .bold))
                HStack(spacing: 5) {
                    StatusDot(color: codexStatusColor)
                    Text(codexStatusText)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer()
            SettingsLink {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .hoverBackground()
            }
            .buttonStyle(.plain)
            .help("Settings")
        }
    }

    private var codexStatusColor: Color {
        if state.codexApp == nil { return .red }
        if state.restartPending { return .orange }
        return state.codexRunning ? .green : .gray
    }

    private var codexStatusText: String {
        guard state.codexApp != nil else { return "Codex app not found" }
        if state.restartPending { return "Codex running · restart to apply" }
        let status = state.codexRunning ? "Codex running" : "Codex not running"
        if let effort = state.configState?.reasoningEffort { return "\(status) · effort \(effort)" }
        return status
    }

    // MARK: Banners

    private var hasBanners: Bool {
        (state.switchState.isBusy && state.switchingTarget == nil)
            || (state.restartPending && !state.switchState.isBusy)
            || state.lastError != nil || state.configError != nil || state.policyRestriction != nil
            || !(state.configState?.activeProfileOverrides.isEmpty ?? true)
            || state.pendingTransaction != nil || !state.envWarnings.isEmpty
    }

    @ViewBuilder
    private var banners: some View {
        VStack(spacing: 6) {
            if state.switchState.isBusy && state.switchingTarget == nil {
                Banner(kind: .progress, message: state.switchState.label)
            }
            if state.restartPending && !state.switchState.isBusy {
                Banner(kind: .info, message: "Codex is still running with the previous provider.", actions: [("Restart Codex", { state.restartCodex() })])
            }
            if let error = state.lastError {
                Banner(kind: .error, message: error, onDismiss: { state.dismissError() })
            }
            if let error = state.configError {
                Banner(kind: .error, message: error)
            }
            if let restriction = state.policyRestriction {
                Banner(kind: .error, message: "Managed policy: \(restriction)")
            }
            if let overrides = state.configState?.activeProfileOverrides, !overrides.isEmpty {
                Banner(kind: .warning, message: "Active Codex profile overrides \(overrides.joined(separator: ", ")). Switching is disabled until it is removed.")
            }
            if let tx = state.pendingTransaction {
                Banner(kind: .warning, message: "A switch to \(tx.target) was interrupted.", actions: [
                    ("Restore Backup", { state.recoverPendingTransaction() }),
                    ("Keep Current", { state.dismissPendingTransaction() }),
                ])
            }
            ForEach(state.envWarnings, id: \.self) { Banner(kind: .warning, message: $0) }
        }
    }

    // MARK: Actions

    private var actions: some View {
        let bedrock = state.currentProvider?.provider.flatMap { $0.isBedrock ? $0 : nil } ?? .bedrockRuntime
        let awsBusy = state.awsStatus[bedrock] == .checking
        return VStack(spacing: 4) {
            SectionLabel("Actions")
            HStack(spacing: 4) {
                ActionTile(title: "Restart Codex", symbol: "arrow.clockwise", tint: .blue,
                           isWorking: state.switchState.isBusy && state.switchingTarget == nil) {
                    state.restartCodex()
                }
                .disabled(state.codexApp == nil || state.switchState.isBusy)
                ActionTile(title: "Open Codex", symbol: "macwindow", tint: .teal) {
                    state.openCodex()
                }
                .disabled(state.codexApp == nil)
                ActionTile(title: "AWS Login", symbol: "key.fill", tint: .orange, isWorking: awsBusy) {
                    state.ssoLogin(bedrock)
                }
                .help("aws sso login for \(bedrock.displayName)")
                ActionTile(title: "Check AWS", symbol: "checkmark.shield.fill", tint: .green) {
                    for p in Provider.allCases where p.isBedrock { state.checkAWS(p) }
                }
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack {
            if let date = state.backups.first?.createdAt {
                Label("Last backup \(date.formatted(.relative(presentation: .named)))", systemImage: "clock.arrow.circlepath")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                NSApp.terminate(nil)
            } label: {
                Label("Quit", systemImage: "power")
                    .font(.system(size: 11.5))
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .hoverBackground()
            }
            .buttonStyle(.plain)
            .keyboardShortcut("q")
        }
    }
}
