import CodexProviderSwitcherCore
import SwiftUI

struct BedrockSettingsView: View {
    @Environment(AppState.self) private var state
    @State private var endpoint: Provider = .bedrockRuntime

    private static let commonRegions = ["us-east-1", "us-east-2", "us-west-2", "ap-northeast-1", "ap-southeast-2", "eu-central-1", "eu-west-1"]

    var body: some View {
        @Bindable var state = state
        let binding = Binding(
            get: { state.profile(for: endpoint) },
            set: { state.updateProfile($0) }
        )
        Form {
            Section {
                Picker("Endpoint type", selection: $endpoint) {
                    Text("Runtime (cross-region)").tag(Provider.bedrockRuntime)
                    Text("Mantle (in-region)").tag(Provider.bedrockMantle)
                }
            }
            Section("AWS") {
                LabeledContent("AWS profile") {
                    HStack {
                        TextField("", text: optionalText(binding.awsProfile), prompt: Text("default credential chain"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                        Menu {
                            if state.awsProfiles.isEmpty {
                                Button("Load profiles (aws configure list-profiles)") { state.loadAWSProfiles() }
                            }
                            ForEach(state.awsProfiles, id: \.self) { p in
                                Button(p) { binding.wrappedValue.awsProfile = p }
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Choose a profile from ~/.aws/config")
                    }
                }
                LabeledContent("AWS region") {
                    HStack {
                        TextField("", text: optionalText(binding.awsRegion), prompt: Text("required"))
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                        Menu {
                            ForEach(Self.commonRegions, id: \.self) { r in
                                Button(r) { binding.wrappedValue.awsRegion = r }
                            }
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .help("Common regions")
                    }
                }
                LabeledContent("Status") {
                    Text(state.awsStatus[endpoint]?.label ?? AuthenticationStatus.unknown.label)
                        .textSelection(.enabled)
                        .lineLimit(3)
                }
                HStack {
                    Button("Check Credentials") { state.checkAWS(endpoint) }
                    Button("AWS SSO Login") { state.ssoLogin(endpoint) }
                    Button("Connection Test (list models)") { state.loadModels(endpoint) }
                }
                Text("STS only proves the credentials are valid, not that the account can invoke Bedrock models. The connection test lists models (no inference charges).")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Verify AWS credentials before switching", isOn: $state.settings.verifyAWSBeforeSwitch)
                PathField(title: "AWS CLI", placeholder: state.awsCLIPath ?? "Auto-detect", path: $state.settings.awsCLIPath, chooseDirectories: false)
            }
            Section("Applied when switching to \(endpoint.displayName)") {
                StringOverrideEditor(
                    title: "Model ID",
                    value: binding.model,
                    suggestions: state.awsModels[endpoint] ?? [],
                    placeholder: endpoint == .bedrockRuntime ? "e.g. global.openai.…" : "e.g. openai.…"
                )
                StringOverrideEditor(title: "Reasoning effort", value: binding.reasoningEffort, suggestions: ReasoningEffortOptions.values, allowsFreeText: false)
                StringOverrideEditor(title: "Web search", value: binding.webSearch, suggestions: ["disabled", "cached", "indexed", "live"], allowsFreeText: false)
                Text("Model availability differs by region; no model IDs are hard-coded. On first use web_search is set to \"disabled\".")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if !state.envWarnings.isEmpty {
                Section(".env") {
                    ForEach(state.envWarnings, id: \.self) { Text("⚠︎ \($0)") }
                }
            }
            RememberedSection(provider: endpoint)
        }
        .formStyle(.grouped)
        .onAppear {
            if case .known(let p) = state.currentProvider, p.isBedrock { endpoint = p }
            if state.awsProfiles.isEmpty { state.loadAWSProfiles() }
        }
    }

    private func optionalText(_ binding: Binding<String?>) -> Binding<String> {
        Binding(get: { binding.wrappedValue ?? "" }, set: { binding.wrappedValue = $0.isEmpty ? nil : $0 })
    }
}
