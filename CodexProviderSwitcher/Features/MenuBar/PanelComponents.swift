import SwiftUI

/// Rounded, hover-highlighted row background used throughout the panel.
struct HoverBackground: ViewModifier {
    var isSelected = false
    var tint: Color = .accentColor
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isSelected ? tint.opacity(0.14) : (hovering ? Color.primary.opacity(0.07) : .clear))
            }
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isSelected ? tint.opacity(0.45) : .clear, lineWidth: 1)
            }
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onHover { hovering = $0 }
            .animation(.easeOut(duration: 0.12), value: hovering)
    }
}

extension View {
    func hoverBackground(selected: Bool = false, tint: Color = .accentColor) -> some View {
        modifier(HoverBackground(isSelected: selected, tint: tint))
    }
}

struct SectionLabel: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title.uppercased())
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(.secondary)
            .tracking(0.6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
    }
}

struct ActionTile: View {
    let title: String
    let symbol: String
    var tint: Color = .accentColor
    var isWorking = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                ZStack {
                    Circle().fill(tint.opacity(0.15))
                    if isWorking {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(tint)
                    }
                }
                .frame(width: 32, height: 32)
                Text(title)
                    .font(.system(size: 10.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .hoverBackground()
        }
        .buttonStyle(.plain)
    }
}

struct Banner: View {
    enum Kind {
        case progress, info, warning, error

        var tint: Color {
            switch self {
            case .progress: return .accentColor
            case .info: return .blue
            case .warning: return .orange
            case .error: return .red
            }
        }

        var symbol: String {
            switch self {
            case .progress: return ""
            case .info: return "info.circle.fill"
            case .warning: return "exclamationmark.triangle.fill"
            case .error: return "xmark.octagon.fill"
            }
        }
    }

    let kind: Kind
    let message: String
    var actions: [(String, () -> Void)] = []
    var onDismiss: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Group {
                if kind == .progress {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: kind.symbol).foregroundStyle(kind.tint)
                }
            }
            .frame(width: 16, height: 16)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(.system(size: 11.5))
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                if !actions.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(actions.indices, id: \.self) { i in
                            Button(actions[i].0, action: actions[i].1)
                                .controlSize(.small)
                        }
                    }
                }
            }
            Spacer(minLength: 0)
            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(kind.tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct StatusDot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 7, height: 7)
            .shadow(color: color.opacity(0.6), radius: 2)
    }
}
