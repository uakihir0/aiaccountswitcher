import AppKit
import CodexProviderSwitcherCore
import SwiftUI

/// Visual identity per provider. Drop a PNG/PDF named `provider-openai`,
/// `provider-amazon-bedrock-runtime` or `provider-amazon-bedrock` into the
/// Resources folder to replace the SF Symbol with your own icon.
struct ProviderStyle {
    let symbol: String
    let title: String

    static func of(_ provider: Provider) -> ProviderStyle {
        switch provider {
        case .openai: return ProviderStyle(symbol: "bubble.left.and.text.bubble.right", title: "ChatGPT")
        case .bedrockRuntime: return ProviderStyle(symbol: "globe", title: "Bedrock Runtime")
        case .bedrockMantle: return ProviderStyle(symbol: "mappin.and.ellipse", title: "Bedrock Mantle")
        }
    }

    static func customImage(for provider: Provider) -> NSImage? {
        NSImage(named: "provider-\(provider.rawValue)")
    }
}

struct ProviderIcon: View {
    let provider: Provider
    var isActive = false
    var size: CGFloat = 24

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(isActive ? Color.accentColor : Color.primary.opacity(0.08))
            if let image = ProviderStyle.customImage(for: provider) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.2)
            } else {
                Image(systemName: ProviderStyle.of(provider).symbol)
                    .font(.system(size: size * 0.5, weight: .medium))
                    .foregroundStyle(isActive ? Color.white : Color.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}
