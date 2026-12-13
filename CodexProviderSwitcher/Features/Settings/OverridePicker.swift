import CodexProviderSwitcherCore
import SwiftUI

/// Edits a `ManagedOverride<String>` with a mode picker and a value field.
struct StringOverrideEditor: View {
    let title: String
    @Binding var value: ManagedOverride<String>
    var suggestions: [String] = []
    var allowsFreeText = true
    var placeholder = ""

    private enum Mode: Hashable { case inherit, remove, set }

    private var mode: Binding<Mode> {
        Binding(
            get: {
                switch value {
                case .inherit: return .inherit
                case .remove: return .remove
                case .set: return .set
                }
            },
            set: { newMode in
                switch newMode {
                case .inherit: value = .inherit
                case .remove: value = .remove
                case .set: value = .set(value.setValue ?? suggestions.first ?? "")
                }
            }
        )
    }

    private var text: Binding<String> {
        Binding(get: { value.setValue ?? "" }, set: { value = .set($0) })
    }

    var body: some View {
        LabeledContent(title) {
            VStack(alignment: .leading, spacing: 4) {
                Picker("", selection: mode) {
                    Text("Remembered per provider").tag(Mode.inherit)
                    Text("Codex default (remove key)").tag(Mode.remove)
                    Text("Set explicitly").tag(Mode.set)
                }
                .labelsHidden()
                if case .set = value {
                    HStack {
                        if allowsFreeText {
                            TextField("", text: text, prompt: Text(placeholder))
                                .labelsHidden()
                                .textFieldStyle(.roundedBorder)
                        }
                        if !suggestions.isEmpty {
                            Menu {
                                ForEach(suggestions, id: \.self) { s in
                                    Button(s) { value = .set(s) }
                                }
                            } label: {
                                if allowsFreeText {
                                    Image(systemName: "chevron.down")
                                } else {
                                    Text(value.setValue ?? "Choose")
                                }
                            }
                            .menuStyle(.borderlessButton)
                            .menuIndicator(allowsFreeText ? .hidden : .visible)
                            .fixedSize()
                        }
                    }
                }
            }
        }
    }
}

struct BoolOverrideEditor: View {
    let title: String
    @Binding var value: ManagedOverride<Bool>

    private enum Mode: Hashable { case inherit, remove, on, off }

    var body: some View {
        Picker(title, selection: Binding<Mode>(
            get: {
                switch value {
                case .inherit: return .inherit
                case .remove: return .remove
                case .set(let b): return b ? .on : .off
                }
            },
            set: {
                switch $0 {
                case .inherit: value = .inherit
                case .remove: value = .remove
                case .on: value = .set(true)
                case .off: value = .set(false)
                }
            }
        )) {
            Text("Remembered per provider").tag(Mode.inherit)
            Text("Codex default (remove key)").tag(Mode.remove)
            Text("On").tag(Mode.on)
            Text("Off").tag(Mode.off)
        }
    }
}

enum ReasoningEffortOptions {
    static let values = ["minimal", "low", "medium", "high", "xhigh"]
}
