import AppKit
import SwiftUI
import UserNotifications

@main
struct HibiApp: App {
    @State private var state = AppState()
    @Environment(\.openWindow) private var openWindow
    @NSApplicationDelegateAdaptor(WindowDelegate.self) private var delegate

    var body: some Scene {
        let _ = configureDelegate()
        Window("Hibi", id: "main") {
            Root(state: state)
                .frame(minWidth: snapshotSize?.width ?? 640, maxWidth: snapshotSize?.width ?? .infinity,
                       minHeight: snapshotContentHeight ?? 508, maxHeight: snapshotContentHeight ?? .infinity)
                .background(WindowReader { delegate.mainWindow = $0 })
                .onAppear { delegate.refresh() }
        }
        .defaultSize(width: snapshotSize?.width ?? 1100, height: snapshotSize?.height ?? 760)
        .windowResizability(snapshotSize == nil ? .contentMinSize : .contentSize)
        .defaultLaunchBehavior(.presented)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("New Habit") {
                    openWindow(id: "main")
                    state.add()
                }
                .keyboardShortcut("n")
                .disabled(state.repo == nil)

                Button("New Event") {
                    openWindow(id: "main")
                    state.section = .calendar
                    state.addEvent()
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(state.repo == nil)
            }
            CommandGroup(after: .windowArrangement) {
                Button("Open Main Window") { openWindow(id: "main") }
                    .keyboardShortcut("0")
            }
            CommandMenu("Navigate") {
                Button("Today") { navigate(.today) }.keyboardShortcut("1")
                Button("Habits") { navigate(.habits) }.keyboardShortcut("2")
                Button("Journey") { navigate(.journey) }.keyboardShortcut("3")
                Button("Focus") { navigate(.focus) }.keyboardShortcut("4")
                Button("Calendar") { navigate(.calendar) }.keyboardShortcut("5")
                Button("Journal") { navigate(.journal) }.keyboardShortcut("6")
                Button("Teleprompter") { navigate(.teleprompter) }.keyboardShortcut("7")
                Divider()
                Button("Command Palette") { state.commandPaletteOpen.toggle() }.keyboardShortcut("k")
                Button("Quick Capture") { state.quickCapture.toggle(state: state) }
                    .keyboardShortcut(.space, modifiers: [.command, .shift])
                Button(state.zenMode ? "Exit Zen Mode" : "Zen Mode") { state.zenMode.toggle() }
                    .keyboardShortcut("f", modifiers: [.command, .shift])
            }
        }

        Settings {
            PreferencesView(state: state)
                .hibiAppearance(state)
        }

        MenuBarExtra(isInserted: $state.preferences.menuBarVisible) {
            QuickMenu(state: state)
                .hibiAppearance(state)
        } label: {
            if state.pomodoro.isRunning {
                Label(state.pomodoro.formattedRemaining, systemImage: "timer")
            } else {
                Label("Hibi", systemImage: "checkmark.circle")
            }
        }
        .menuBarExtraStyle(.window)
    }

    private func configureDelegate() {
        let open = openWindow
        let state = state
        delegate.reopen = { open(id: "main") }
        delegate.onRefresh = { state.refresh() }
        delegate.nextMidnight = { state.repo?.nextMidnight ?? .distantFuture }
    }

    // The unified title bar occupies 52 points above the detail content.
    private var snapshotContentHeight: CGFloat? { snapshotSize.map { $0.height - 52 } }

    private var snapshotSize: CGSize? {
        guard state.testing else { return nil }
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-minimum") { return CGSize(width: 760, height: 560) }
        if arguments.contains("-default-size") { return CGSize(width: 1100, height: 760) }
        return nil
    }

    private func navigate(_ section: Section) {
        state.section = section
        if delegate.mainWindow?.isVisible != true { openWindow(id: "main") }
    }
}

@MainActor
final class WindowDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    weak var mainWindow: NSWindow?
    var reopen: (() -> Void)?
    var onRefresh: (() -> Void)?
    private var timer: Timer?
    var nextMidnight: (() -> Date)?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if mainWindow?.isVisible != true { reopen?() }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationDidBecomeActive(_ notification: Notification) { refresh() }

    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate = self
        NotificationCenter.default.addObserver(self, selector: #selector(timeChanged), name: .NSSystemTimeZoneDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(timeChanged), name: .NSSystemClockDidChange, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(timeChanged), name: NSWorkspace.didWakeNotification, object: nil)
        refresh()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }

    @objc func timeChanged(_ notification: Notification) { refresh() }

    func refresh() {
        onRefresh?()
        timer?.invalidate()
        guard let next = nextMidnight?() else { return }
        let timer = Timer(fire: next, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }
}

private struct WindowReader: NSViewRepresentable {
    let configure: (NSWindow) -> Void

    func makeNSView(context: Context) -> Observer {
        let observer = Observer()
        observer.configure = configure
        return observer
    }

    func updateNSView(_ nsView: Observer, context: Context) {
        nsView.configure = configure
        if let window = nsView.window { configure(window) }
    }

    final class Observer: NSView {
        var configure: ((NSWindow) -> Void)?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            configure?(window)
        }
    }
}

extension View {
    func hibiAppearance(_ state: AppState) -> some View {
        preferredColorScheme(state.appearance).tint(Palette.accentText)
    }

    func notice(_ item: Binding<Notice?>) -> some View {
        alert(item.wrappedValue?.title ?? "", isPresented: Binding(
            get: { item.wrappedValue != nil },
            set: { if !$0 { item.wrappedValue = nil } }
        )) {
            Button("OK", role: .cancel) { item.wrappedValue = nil }
        } message: {
            Text(item.wrappedValue?.message ?? "")
        }
    }
}

struct Root: View {
    @Bindable var state: AppState

    var body: some View {
        Group {
            if let repo = state.repo {
                NavigationSplitView(columnVisibility: $state.columnVisibility) {
                    List(Section.allCases, selection: $state.section) { section in
                        Label(section.rawValue, systemImage: section.icon)
                            .tag(section)
                            .accessibilityIdentifier("nav.\(section.rawValue.lowercased())")
                    }
                    .safeAreaInset(edge: .bottom, alignment: .leading) {
                        VStack(alignment: .leading, spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("hibi.").font(.title2.weight(.semibold))
                                Text("日々").font(.caption).foregroundStyle(.secondary)
                            }
                            if let siteURL = URL(string: "https://ihsaanwant.in") {
                                Link(destination: siteURL) {
                                    HStack(spacing: 4) {
                                        Text("Created with")
                                        Image(systemName: "heart.fill")
                                            .foregroundStyle(Palette.danger)
                                        Text("by Ihsaan Want")
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(Palette.secondary)
                                }
                                .buttonStyle(.plain)
                                .help("Visit ihsaanwant.in")
                            }
                        }
                        .padding(.horizontal, 20).padding(.vertical, 16)
                        .accessibilityLabel("Hibi")
                    }
                    .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 250)
                } detail: {
                    switch state.section ?? .today {
                    case .today: Today(state: state, repo: repo)
                    case .habits: HabitsView(state: state, repo: repo)
                    case .journey: JourneyView(state: state, repo: repo)
                    case .focus: FocusView(state: state, repo: repo, timer: state.pomodoro, ambient: state.ambient)
                    case .calendar: CalendarView(state: state, repo: repo)
                    case .journal: NotesView(state: state, repo: repo)
                    case .teleprompter: TeleprompterView(state: state, repo: repo)
                    }
                }
                .toolbar {
                    ToolbarItem {
                        Button("Command Palette", systemImage: "command") {
                            state.commandPaletteOpen.toggle()
                        }
                        .help("Command Palette (⌘K)")
                    }
                    ToolbarItem {
                        if state.section == .calendar {
                            Button("New Event", systemImage: "plus") { state.addEvent() }
                                .accessibilityIdentifier("toolbar.add")
                        } else {
                            Button("Add Habit", systemImage: "plus", action: state.add)
                                .accessibilityIdentifier("toolbar.add")
                        }
                    }
                }
                .sheet(item: $state.editor) { habit in
                    HabitEditor(state: state, repo: repo, habit: habit)
                }
                .sheet(item: $state.eventEditor) { event in
                    EventEditor(state: state, repo: repo, event: event)
                }
                .overlay {
                    if state.commandPaletteOpen {
                        ZStack {
                            Color.black.opacity(0.25)
                                .ignoresSafeArea()
                                .onTapGesture { state.commandPaletteOpen = false }
                            CommandPalette(state: state, repo: repo)
                        }
                    }
                }
            } else {
                ContentUnavailableView {
                    Label("Hibi couldn’t open your data", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text("Quit and reopen Hibi. If the problem persists, preserve your app container and contact support before attempting recovery.\n\n\(state.recovery ?? "")")
                        .textSelection(.enabled)
                }
            }
        }
        .hibiAppearance(state)
        .notice($state.notice)
        .onChange(of: state.pomodoro.isRunning) { state.syncIsland() }
        .onChange(of: state.teleprompter.isOnIsland) { state.syncIsland() }
    }
}

struct QuickMenu: View {
    let state: AppState
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismiss) private var dismiss
    @State private var scratchpad = ""

    var body: some View {
        let appearanceName: NSAppearance.Name? = switch state.appearance {
        case .light: .aqua
        case .dark: .darkAqua
        default: nil
        }
        VStack(alignment: .leading, spacing: 16) {
            Text("Today").font(.title2.weight(.semibold))
            if let repo = state.repo {
                Text(repo.days.label(repo.today)).font(.callout).foregroundStyle(Palette.secondary)
                if repo.todayHabits.isEmpty {
                    Text("Nothing scheduled today.").foregroundStyle(Palette.secondary)
                } else {
                    TodayChecklist(repo: repo, compact: true)
                }
                Divider()
                HStack(spacing: 6) {
                    TextField("Quick note…", text: $scratchpad)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { saveQuickNote(repo) }
                    Button("Save") { saveQuickNote(repo) }
                        .disabled(scratchpad.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } else {
                Text("Open Hibi for data recovery instructions.")
            }
            if state.pomodoro.isRunning || state.pomodoro.remainingSeconds < state.pomodoro.totalSeconds {
                Divider()
                HStack {
                    Label("\(state.pomodoro.phase.title) · \(state.pomodoro.formattedRemaining)", systemImage: "timer")
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    Button(state.pomodoro.isRunning ? "Pause" : "Resume") {
                        state.pomodoro.toggle()
                    }
                    .controlSize(.small)
                }
            }
            Divider()
            HStack {
                Button("Open Hibi") {
                    dismiss()
                    openWindow(id: "main")
                    NSApp.activate()
                }
                Spacer()
                Button("Quit Hibi") { NSApp.terminate(nil) }
            }
        }
        .padding(16).frame(width: 320)
        .background(Palette.canvas)
        .background(WindowReader { window in
            if window.appearance?.name != appearanceName {
                window.appearance = appearanceName.flatMap { NSAppearance(named: $0) }
            }
        })
        .onAppear { state.refresh() }
    }

    private func saveQuickNote(_ repo: Repository) {
        if state.saveQuickNote(scratchpad) { scratchpad = "" }
    }
}
