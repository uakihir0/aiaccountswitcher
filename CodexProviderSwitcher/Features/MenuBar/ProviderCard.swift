import CodexProviderSwitcherCore
import SwiftUI

struct ProviderCard: View {
    @Environment(AppState.self) private var state
    let provider: Provider

    private var style: ProviderStyle { .of(provider) }
    private var isCurrent: Bool { state.currentProvider == .known(provider) }
    private var isSwitchingHere: Bool { state.switchingTarget == provider && state.switchState.isBusy }

    var body: some View {
        Button {
            state.switchTo(provider)
        } label: {
            HStack(spacing: 10) {
                ProviderIcon(provider: provider)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(style.title)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        Text(style.caption)
                            .font(.system(size: 9, weight: .semibold))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(style.tint.opacity(0.15), in: Capsule())
                            .foregroundStyle(style.tint)
                    }
                    subtitle
                }
                Spacer(minLength: 4)
                trailing
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)
            .hoverBackground(selected: isCurrent, tint: style.tint)
        }
        .buttonStyle(.plain)
        .disabled(state.switchState.isBusy || state.policyRestriction != nil)
        .contextMenu { contextMenu }
        .help(isCurrent ? "Current provider" : "Switch Codex to \(provider.displayName)")
    }

    @ViewBuilder
    private var subtitle: some View {
        if isSwitchingHere {
            Text(state.switchState.label)
                .font(.system(size: 11))
                .foregroundStyle(style.tint)
        } else {
            VStack(alignment: .leading, spacing: 1) {
                detail("cpu", state.displayModel(for: provider) ?? "Default model")
                if provider.isBedrock {
                    let aws = state.resolvedAWS(for: provider)
                    HStack(spacing: 8) {
                        detail("person.crop.circle", aws.profile ?? "default chain")
                        detail("mappin.circle", aws.region ?? "no region")
                    }
                } else {
                    detail(state.chatGPTAuth == .chatGPT ? "person.crop.circle.badge.checkmark" : "person.crop.circle.badge.exclamationmark",
                           state.chatGPTAuth == .chatGPT ? "Signed in with ChatGPT" : "Not signed in")
                }
            }
        }
    }

    private func detail(_ symbol: String, _ text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.system(size: 9.5))
                .frame(width: 12)
            Text(text)
                .lineLimit(1)
                .truncationMode(.middle)
        }
        .font(.system(size: 11))
        .foregroundStyle(.secondary)
    }

    @ViewBuilder
    private var trailing: some View {
        HStack(spacing: 8) {
            if provider.isBedrock {
                awsIndicator
            }
            if isSwitchingHere {
                ProgressView().controlSize(.small)
            } else if isCurrent {
                Image(systemName: state.restartPending ? "arrow.clockwise.circle.fill" : "checkmark.circle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(state.restartPending ? Color.orange : style.tint)
                    .help(state.restartPending ? "Saved in config.toml — restart Codex to apply" : "Active")
            } else {
                Image(systemName: "circle")
                    .font(.system(size: 17))
                    .foregroundStyle(.quaternary)
            }
        }
    }

    @ViewBuilder
    private var awsIndicator: some View {
        switch state.awsStatus[provider] {
        case .authenticated(let detail):
            StatusDot(color: .green).help("AWS: \(detail)")
        case .expired(let m):
            StatusDot(color: .orange).help("AWS session expired — \(m)")
        case .failed(let m), .unavailable(let m):
            StatusDot(color: .red).help("AWS: \(m)")
        case .checking:
            ProgressView().controlSize(.mini)
        case .unknown, nil:
            StatusDot(color: .gray.opacity(0.5)).help("AWS credentials not checked")
        }
    }

    @ViewBuilder
    private var contextMenu: some View {
        if provider.isBedrock {
            Button("Check AWS Credentials") { state.checkAWS(provider) }
            Button("AWS SSO Login") { state.ssoLogin(provider) }
            Divider()
        }
        SettingsLink { Text("Edit \(provider.displayName) Settings…") }
    }
}
