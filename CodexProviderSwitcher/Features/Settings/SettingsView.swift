import SwiftUI

struct SettingsView: View {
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
        .frame(width: 620, height: 520)
        .onAppear { NSApp.activate() }
    }
}
