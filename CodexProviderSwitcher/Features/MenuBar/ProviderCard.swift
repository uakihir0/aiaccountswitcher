import CodexProviderSwitcherCore
import SwiftUI

/// One selectable provider row.
struct ProviderCard: View {
    @Environment(AppState.self) private var state
    let provider: Provider

    private var isCurrent: Bool { state.currentProvider == .known(provider) }
    private var isSwitchingHere: Bool { state.switchingTarget == provider && state.switchState.isBusy }

    var body: some View {
        Button {
            state.switchTo(provider)
        } label: {
            HStack(spacing: 9) {
                ProviderIcon(provider: provider, isActive: isCurrent)
                VStack(alignment: .leading, spacing: 1) {
                    Text(ProviderStyle.of(provider).title)
                        .font(.system(size: 13, weight: isCurrent ? .semibold : .regular))
                    subtitle
                }
                Spacer(minLength: 6)
                trailing
                    .frame(width: 16)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .hoverHighlight()
        }
        .buttonStyle(.plain)
        .disabled(state.switchState.isBusy || state.policyRestriction != nil)
        .contextMenu { contextMenu }
        .help(help)
    }

    @ViewBuilder
    private var subtitle: some View {
        Group {
            if isSwitchingHere {
                Text(state.switchState.label)
            } else if let warning = authWarning {
                Text(warning).foregroundStyle(.orange)
            } else {
                Text(details)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .truncationMode(.tail)
    }

    private var details: String {
        let model = state.displayModel(for: provider) ?? "Default model"
        guard provider.isBedrock else { return model }
        return "\(model) · \(state.resolvedAWS(for: provider).region ?? "no region")"
    }

    /// Only surfaced when something needs attention.
    private var authWarning: String? {
        if provider == .openai {
            return state.chatGPTAuth == .chatGPT ? nil : "Not signed in to ChatGPT"
        }
        switch state.awsStatus[provider] {
        case .expired: return "AWS session expired — sign in"
        case .failed: return "AWS credentials invalid"
        case .unavailable: return "AWS CLI not found"
        default: return nil
        }
    }

    private var help: String {
        var lines = [provider.displayName]
        if provider.isBedrock {
            let aws = state.resolvedAWS(for: provider)
            lines.append("Profile: \(aws.profile ?? "default chain") · Region: \(aws.region ?? "-")")
            lines.append("AWS: \(state.awsStatus[provider]?.label ?? AuthenticationStatus.unknown.label)")
        }
        if isCurrent && state.restartPending { lines.append("Saved — restart Codex to apply") }
        return lines.joined(separator: "\n")
    }

    @ViewBuilder
    private var trailing: some View {
        if isSwitchingHere {
            ProgressView().controlSize(.mini)
        } else if isCurrent {
            Image(systemName: state.restartPending ? "arrow.clockwise" : "checkmark")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(state.restartPending ? Color.orange : Color.accentColor)
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        if provider.isBedrock {
            Button("Check AWS Credentials") { state.checkAWS(provider) }
            Button("AWS SSO Login") { state.ssoLogin(provider) }
            Divider()
        }
        SettingsLink { Text("Settings…") }
    }
}
