import CodexProviderSwitcherCore
import SwiftUI

struct ChatGPTSettingsView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let binding = Binding(
            get: { state.profile(for: .openai) },
            set: { state.updateProfile($0) }
        )
        Form {
            Section("Authentication") {
                LabeledContent("Status", value: state.chatGPTAuth.label)
                Text("The switcher never logs out, deletes auth.json or refreshes tokens. ChatGPT credentials stay managed by Codex while Bedrock is in use.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Applied when switching to ChatGPT") {
                StringOverrideEditor(title: "Default model", value: binding.model, placeholder: "e.g. gpt-5.5")
                StringOverrideEditor(title: "Reasoning effort", value: binding.reasoningEffort, suggestions: ReasoningEffortOptions.values, allowsFreeText: false)
                BoolOverrideEditor(title: "Fast mode (features.fast_mode)", value: binding.fastMode)
            }
            RememberedSection(provider: .openai)
        }
        .formStyle(.grouped)
    }
}

/// Shows the managed-key values remembered for a provider.
struct RememberedSection: View {
    @Environment(AppState.self) private var state
    let provider: Provider

    var body: some View {
        Section("Remembered from last use") {
            if let snapshot = state.profiles.snapshots[provider.rawValue] {
                if snapshot.values.isEmpty {
                    Text("No managed keys were set.").foregroundStyle(.secondary)
                }
                ForEach(snapshot.values.keys.sorted(), id: \.self) { key in
                    LabeledContent(key, value: snapshot.values[key] ?? "")
                        .font(.system(.body, design: .monospaced))
                }
                Text("Captured \(snapshot.capturedAt.formatted())").font(.caption).foregroundStyle(.secondary)
            } else {
                Text("Nothing yet — remembered automatically when you switch away from this provider.")
                    .foregroundStyle(.secondary)
            }
        }
    }
}
