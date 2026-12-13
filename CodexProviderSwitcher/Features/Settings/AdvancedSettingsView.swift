import AppKit
import CodexProviderSwitcherCore
import SwiftUI

struct AdvancedSettingsView: View {
    @Environment(AppState.self) private var state
    @State private var confirmRestore: BackupMetadata?

    var body: some View {
        Form {
            Section("Codex configuration") {
                LabeledContent("config.toml", value: state.paths.config.path)
                HStack {
                    Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([state.paths.config]) }
                    Button("Open") { NSWorkspace.shared.open(state.paths.config) }
                    Button("Reload") { state.refresh() }
                }
            }
            Section("Backups (latest 20)") {
                if state.backups.isEmpty {
                    Text("No backups yet.").foregroundStyle(.secondary)
                }
                ForEach(state.backups) { backup in
                    HStack {
                        VStack(alignment: .leading) {
                            Text(backup.createdAt.formatted(date: .abbreviated, time: .standard))
                            Text("\(backup.provider) — \(backup.reason)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Show") {
                            NSWorkspace.shared.activateFileViewerSelecting([BackupManager().url(for: backup.id)])
                        }
                        Button("Restore…") { confirmRestore = backup }
                            .disabled(state.switchState.isBusy)
                    }
                }
            }
            Section("Log") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(state.log.reversed()) { entry in
                            Text("\(entry.date.formatted(date: .omitted, time: .standard))  \(entry.level.rawValue.uppercased())  \(entry.message)")
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(entry.level == .error ? .red : entry.level == .warning ? .orange : .primary)
                                .textSelection(.enabled)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 120)
                Text("Detailed logs: Console.app, subsystem \"CodexProviderSwitcher\".")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .confirmationDialog(
            "Restore this backup?",
            isPresented: Binding(get: { confirmRestore != nil }, set: { if !$0 { confirmRestore = nil } }),
            presenting: confirmRestore
        ) { backup in
            Button("Restore") { state.restore(backupID: backup.id) }
            Button("Cancel", role: .cancel) {}
        } message: { backup in
            Text("config.toml will be replaced with the backup from \(backup.createdAt.formatted()). The current file is backed up first; Codex is restarted if it is running.")
        }
    }
}
