import AppKit
import SwiftUI
import UniformTypeIdentifiers
import UserNotifications

@MainActor
func openNotificationSettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
        NSWorkspace.shared.open(url)
    }
}

struct PreferencesView: View {
    @Bindable var state: AppState
    @State private var notice: Notice?
    @State private var restore: RestorePreview?
    @State private var resetting = false

    private struct RestorePreview: Identifiable {
        let id = UUID()
        let backup: Backup
        let future: Int
    }

    var body: some View {
        Form {
            SwiftUI.Section("Appearance") {
                Picker("Theme", selection: $state.preferences.theme) {
                    ForEach(ThemeChoice.allCases, id: \.self) { Text($0.rawValue.capitalized).tag($0) }
                }
                Toggle("Show Hibi in the menu bar", isOn: $state.preferences.menuBarVisible)
            }
            SwiftUI.Section("Notifications") {
                LabeledContent("Permission", value: permission)
                Button("Open Notification Settings", action: openNotificationSettings)
                Toggle("Evening wind-down reflection", isOn: $state.preferences.eveningWindDownEnabled)
                if state.preferences.eveningWindDownEnabled {
                    DatePicker("Wind-down time", selection: windDownBinding, displayedComponents: .hourAndMinute)
                }
                if !state.reminderSkipped.isEmpty {
                    Text("\(state.reminderSkipped.count) habits exceed the limit of 60 pending reminders.")
                }
                if let warning = state.reminderWarning { Text(warning).foregroundStyle(Palette.danger) }
                Text("Reminders can arrive after completion. Delivery follows macOS notification and Focus settings.")
                    .font(.callout).foregroundStyle(Palette.secondary)
            }
            SwiftUI.Section("Data") {
                if let repo = state.repo {
                    HStack {
                        Button("Export Backup…") { save(repo, csv: false) }
                            .accessibilityIdentifier("settings.export")
                        Button("Import Backup…") { load(repo) }
                        Button("Export CSV…") { save(repo, csv: true) }
                    }
                    Text("JSON backups and CSV exports contain readable habit data. Share them only with people you trust.")
                        .font(.callout).foregroundStyle(Palette.secondary)
                    HStack {
                        Button(AutoBackupManager.folderName.map { "Auto-Backup: \($0)" } ?? "Choose Auto-Backup Folder…") {
                            if AutoBackupManager.chooseFolder() {
                                _ = AutoBackupManager.writeSnapshot(repo: repo, preferences: state.preferences)
                                notice = Notice(title: "Auto-Backup Enabled", message: "Hibi will save daily JSON snapshots to this folder.")
                            }
                        }
                        if AutoBackupManager.folderName != nil {
                            Button("Snapshot Now") {
                                if AutoBackupManager.writeSnapshot(repo: repo, preferences: state.preferences) {
                                    notice = Notice(title: "Snapshot Saved", message: "Saved today’s JSON snapshot.")
                                }
                            }
                        }
                    }
                    Button("Reset All Data…", role: .destructive) { resetting = true }
                } else {
                    Text("Open the main window for data recovery instructions.")
                }
            }
            SwiftUI.Section("About") {
                LabeledContent("Hibi version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0")
                Text("Better, day by day. Your habits stay on this Mac.")
                    .font(.callout).foregroundStyle(Palette.secondary)
                if let url = URL(string: "https://ihsaanwant.in") {
                    Link(destination: url) {
                        HStack(spacing: 4) {
                            Text("Created with")
                            Image(systemName: "heart.fill")
                                .foregroundStyle(Palette.danger)
                            Text("by Ihsaan Want (ihsaanwant.in)")
                        }
                        .font(.callout)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540, height: 540)
        .onAppear { state.refresh() }
        .notice($notice)
        .confirmationDialog("Replace all Hibi data?", isPresented: Binding(
            get: { restore != nil }, set: { if !$0 { restore = nil } }
        ), titleVisibility: .visible, presenting: restore) { preview in
            Button("Replace Data", role: .destructive) { importBackup(preview.backup) }
        } message: { preview in
            Text("Restore \(preview.backup.habits.count) habits, \(preview.backup.scheduleRevisions.count) schedule revisions and \(preview.backup.completions.count) completions. This replaces your current habits and preferences." +
                 (preview.future > 0 ? " \(preview.future) completions are dated in the future and will count only when those dates arrive." : ""))
        }
        .confirmationDialog("Reset all Hibi data?", isPresented: $resetting, titleVisibility: .visible) {
            Button("Reset All Data", role: .destructive) {
                perform("Couldn’t reset data") {
                    try state.repo?.reset()
                    state.preferences = Preferences()
                    state.pomodoro.updateDurations(focus: 25, shortBreak: 5, longBreak: 15)
                    AutoBackupManager.clearFolder()
                    state.journeyHabit = nil
                    state.editor = nil
                    state.reconcile()
                }
            }
        } message: {
            Text("This permanently removes your habits and history and resets settings. Export a backup first if you want to restore them later.")
        }
    }

    private var windDownBinding: Binding<Date> {
        Binding(
            get: {
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = state.preferences.eveningWindDownHour
                comps.minute = state.preferences.eveningWindDownMinute
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: {
                let comps = Calendar.current.dateComponents([.hour, .minute], from: $0)
                state.preferences.eveningWindDownHour = comps.hour ?? 21
                state.preferences.eveningWindDownMinute = comps.minute ?? 0
            }
        )
    }

    private var permission: String {
        switch state.reminderStatus {
        case .notDetermined: "Asked when you enable a reminder"
        case .denied: "Denied"
        case .authorized: "Allowed"
        case .provisional: "Limited"
        @unknown default: "Unknown"
        }
    }

    private func perform(_ title: String, _ action: () throws -> Void) {
        do { try action() } catch {
            notice = Notice(title: title, message: error.localizedDescription)
        }
    }

    private func save(_ repo: Repository, csv: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [csv ? .commaSeparatedText : .json]
        panel.nameFieldStringValue = csv ? "Hibi-History.csv" : "Hibi-Backup.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        perform("Couldn’t export file") {
            let backup = repo.backup(state.preferences)
            let data = csv ? BackupCodec.csv(backup) : try BackupCodec.encode(backup)
            try data.write(to: url, options: .atomic)
            notice = Notice(title: "Export complete", message: "Saved \(url.lastPathComponent).")
        }
    }

    private func load(_ repo: Repository) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        perform("Couldn’t read backup") {
            let file = try FileHandle(forReadingFrom: url)
            defer { file.closeFile() }
            let input = try file.read(upToCount: BackupCodec.byteLimit + 1) ?? Data()
            repo.refreshDay()
            let (backup, future) = try BackupCodec.read(input, days: repo.days, today: repo.today)
            restore = RestorePreview(backup: backup, future: future)
        }
    }

    private func importBackup(_ backup: Backup) {
        perform("Couldn’t restore backup") {
            try state.repo?.replace(with: backup)
            state.preferences = backup.preferences
            state.journeyHabit = nil
            state.editor = nil
            state.reconcile()
            notice = Notice(title: "Backup restored", message: "Restored \(backup.habits.count) habits and \(backup.completions.count) completions.")
        }
    }
}
