import SwiftUI

/// Subtle hover highlight, similar to a native menu item.
struct HoverHighlight: ViewModifier {
    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(hovering && isEnabled ? 0.08 : 0))
            )
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

extension View {
    func hoverHighlight() -> some View { modifier(HoverHighlight()) }
}

/// A menu-like row: icon, title and optional trailing shortcut.
struct MenuRow: View {
    let title: String
    var symbol: String?
    var shortcut: String?
    var isWorking = false

    var body: some View {
        HStack(spacing: 8) {
            Group {
                if isWorking {
                    ProgressView().controlSize(.mini)
                } else if let symbol {
                    Image(systemName: symbol)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(width: 16)
            Text(title)
            Spacer(minLength: 8)
            if let shortcut {
                Text(shortcut).foregroundStyle(.tertiary)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 8)
        .frame(height: 24)
        .hoverHighlight()
    }
}

struct MenuButton: View {
    let title: String
    var symbol: String?
    var shortcut: String?
    var isWorking = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MenuRow(title: title, symbol: symbol, shortcut: shortcut, isWorking: isWorking)
        }
        .buttonStyle(.plain)
    }
}

struct PanelDivider: View {
    var body: some View {
        Divider().padding(.vertical, 5).padding(.horizontal, 8)
    }
}

/// Compact notice line (warnings, errors, progress).
struct Notice: View {
    enum Kind { case progress, info, warning, error }

    let kind: Kind
    let message: String
    var actions: [(String, () -> Void)] = []
    var onDismiss: (() -> Void)?

    private var color: Color {
        switch kind {
        case .progress, .info: return .secondary
        case .warning: return .orange
        case .error: return .red
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Group {
                switch kind {
                case .progress: ProgressView().controlSize(.mini)
                case .info: Image(systemName: "info.circle")
                case .warning: Image(systemName: "exclamationmark.triangle")
                case .error: Image(systemName: "exclamationmark.circle")
                }
            }
            .font(.system(size: 11))
            .foregroundStyle(color)
            .frame(width: 16)
            VStack(alignment: .leading, spacing: 4) {
                Text(message)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if !actions.isEmpty {
                    HStack(spacing: 10) {
                        ForEach(actions.indices, id: \.self) { i in
                            Button(actions[i].0, action: actions[i].1)
                                .buttonStyle(.link)
                                .font(.system(size: 11.5))
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .help("Dismiss")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
    }
}
