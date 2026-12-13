import AppKit
import CodexProviderSwitcherCore
import SwiftUI

/// Visual identity per provider. Drop a PNG/PDF named `provider-openai`,
/// `provider-amazon-bedrock-runtime` or `provider-amazon-bedrock` into the
/// Resources folder to replace the SF Symbol with your own icon.
struct ProviderStyle {
    let symbol: String
    let tint: Color
    let caption: String
    let title: String

    static func of(_ provider: Provider) -> ProviderStyle {
        switch provider {
        case .openai:
            return ProviderStyle(symbol: "bubble.left.and.text.bubble.right.fill", tint: Color(red: 0.06, green: 0.64, blue: 0.50), caption: "Subscription", title: "ChatGPT")
        case .bedrockRuntime:
            return ProviderStyle(symbol: "globe.americas.fill", tint: Color(red: 1.0, green: 0.60, blue: 0.0), caption: "Cross-Region", title: "Bedrock Runtime")
        case .bedrockMantle:
            return ProviderStyle(symbol: "mappin.and.ellipse", tint: Color(red: 0.55, green: 0.31, blue: 1.0), caption: "In-Region", title: "Bedrock Mantle")
        }
    }

    static func customImage(for provider: Provider) -> NSImage? {
        NSImage(named: "provider-\(provider.rawValue)")
    }
}

struct ProviderIcon: View {
    let provider: Provider
    var size: CGFloat = 30

    var body: some View {
        let style = ProviderStyle.of(provider)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.27, style: .continuous)
                .fill(style.tint.gradient)
            if let image = ProviderStyle.customImage(for: provider) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(size * 0.18)
            } else {
                Image(systemName: style.symbol)
                    .font(.system(size: size * 0.46, weight: .semibold))
                    .foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .shadow(color: style.tint.opacity(0.35), radius: 3, y: 1)
    }
}
