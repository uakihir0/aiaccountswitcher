import SwiftUI

struct SettingsView: View {
    static let size = NSSize(width: 620, height: 520)

    var body: some View {
        TabView {
            GeneralSettingsView()
                .tabItem { Label("General", systemImage: "gearshape") }
            ChatGPTSettingsView()
                .tabItem { Label("ChatGPT", systemImage: "bubble.left.and.text.bubble.right") }
            BedrockSettingsView()
                .tabItem { Label("Amazon Bedrock", systemImage: "cloud") }
            AdvancedSettingsView()
                .tabItem { Label("Advanced", systemImage: "wrench.and.screwdriver") }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .onAppear { NSApp.activate() }
    }
}
