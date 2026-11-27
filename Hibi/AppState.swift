import AppKit
import Observation
import SwiftUI
import SwiftData
import UserNotifications

enum Section: String, CaseIterable, Identifiable {
    case today = "Today", habits = "Habits", journey = "Journey", focus = "Focus", calendar = "Calendar", journal = "Journal", teleprompter = "Teleprompter"
    var id: Self { self }
    var icon: String {
        switch self {
        case .today: "checkmark.circle"
        case .habits: "list.bullet"
        case .journey: "chart.line.uptrend.xyaxis"
        case .focus: "timer"
        case .calendar: "calendar"
        case .journal: "book.closed"
        case .teleprompter: "text.viewfinder"
        }
    }
}

struct Notice: Identifiable {
    var id: String { title + message }
    let title: String
    let message: String
}

@MainActor @Observable
final class AppState {
    let repo: Repository?
    let recovery: String?
    let defaults: UserDefaults
    let notifications: any NotificationClient
    let testing: Bool
    var section: Section? = .today
    var editor: HabitRecord?
    var eventEditor: EventRecord?
    var journeyHabit: UUID?
    var commandPaletteOpen = false
    var zenMode = false {
        didSet {
            columnVisibility = zenMode ? .detailOnly : .all
        }
    }
    var columnVisibility: NavigationSplitViewVisibility = .all
    var islandEnabled = true {
        didSet { syncIsland() }
    }
    let pomodoro: PomodoroTimer
    let ambient = AmbientSoundPlayer()
    let teleprompter = TeleprompterState()
    let island = DynamicIslandController()
    let quickCapture = QuickCaptureController()
    var notice: Notice?
    var reminderStatus: UNAuthorizationStatus = .notDetermined
    var reminderWarning: String?
    var reminderSkipped: Set<UUID> = []
    private var reconciling = false
    private var needsReconciliation = false
    private var shouldAsk = false

    var preferences: Preferences {
        didSet {
            defaults.set(preferences.theme.rawValue, forKey: "theme")
            defaults.set(preferences.menuBarVisible, forKey: "menuBarVisible")
            defaults.set(preferences.eveningWindDownEnabled, forKey: "eveningWindDownEnabled")
            defaults.set(preferences.eveningWindDownHour, forKey: "eveningWindDownHour")
            defaults.set(preferences.eveningWindDownMinute, forKey: "eveningWindDownMinute")
            if preferences.eveningWindDownEnabled != oldValue.eveningWindDownEnabled
                || preferences.eveningWindDownHour != oldValue.eveningWindDownHour
                || preferences.eveningWindDownMinute != oldValue.eveningWindDownMinute {
                reconcile(ask: preferences.eveningWindDownEnabled)
            }
        }
    }

    var appearance: ColorScheme? {
        switch preferences.theme {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    init(arguments: [String] = ProcessInfo.processInfo.arguments, notifications: any NotificationClient = SystemNotifications()) {
        self.notifications = notifications
        testing = arguments.contains("-ui-testing")
        defaults = testing ? (UserDefaults(suiteName: "com.example.hibi.uitesting") ?? .standard) : .standard
        pomodoro = PomodoroTimer(defaults: defaults)
        var prefs = Preferences(theme: ThemeChoice(rawValue: defaults.string(forKey: "theme") ?? "") ?? .system,
                                menuBarVisible: defaults.object(forKey: "menuBarVisible") as? Bool ?? true,
                                eveningWindDownEnabled: defaults.bool(forKey: "eveningWindDownEnabled"),
                                eveningWindDownHour: defaults.object(forKey: "eveningWindDownHour") as? Int ?? 21,
                                eveningWindDownMinute: defaults.object(forKey: "eveningWindDownMinute") as? Int ?? 0)
        if testing, arguments.contains("-dark") { prefs.theme = .dark }
        if testing, arguments.contains("-light") { prefs.theme = .light }
        preferences = prefs
        do {
            let testID = testing ? arguments.first { $0.hasPrefix("-test-store=") }
                .flatMap { UUID(uuidString: String($0.dropFirst("-test-store=".count))) } : nil
            let testURL = testID.map { FileManager.default.temporaryDirectory.appending(path: "\($0.uuidString).store") }
            let container = try Repository.makeContainer(inMemory: testing && testURL == nil, url: testURL)
            if testing, arguments.contains("-sample") {
                try Self.seedSample(in: container)
            }
            let repository = try Repository(container: container)
            repo = repository
            recovery = nil
            pomodoro.onSessionComplete = { [weak self, weak repository] minutes, mode, habitID in
                guard let self, let repository else { return }
                self.perform { try repository.logFocusSession(minutes: minutes, mode: mode, habitID: habitID) }
            }
        } catch {
            repo = nil
            recovery = error.localizedDescription
        }
    }

    private static func seedSample(in container: ModelContainer) throws {
        let days = LocalDays()
        let today = days.key(Date())
        guard let first = days.offset(today, by: -24), let date = days.date(first) else { return }
        let repository = try Repository(container: container, clock: { date })
        guard repository.habits.isEmpty else { return }
        let longName = "Read ten pages of a book and write down one line to remember tomorrow"
        for (index, name) in ["Read ten pages", "Walk in the morning", "Drink a glass of water", String(longName.prefix(60))].enumerated() {
            var draft = repository.draft()
            draft.name = name
            draft.symbol = ["book", "figure.walk", "drop", "pencil"][index]
            draft.colorToken = HabitOptions.colors[index]
            try repository.save(draft, mask: 127)
        }
        var backup = repository.backup(Preferences())
        for (index, habit) in backup.habits.enumerated() {
            for offset in 0...24 {
                guard let day = days.offset(first, by: offset),
                      let stamp = days.date(day),
                      offset == 24 ? index.isMultiple(of: 2) : (offset + index * 3) % (index + 3) > 0 else { continue }
                backup.completions.append(CompletionRecord(habitID: habit.id, dayKey: day, completedAt: stamp))
            }
        }
        try repository.replace(with: backup)
    }

    func report(_ error: Error, title: String = "Something went wrong") {
        notice = Notice(title: title, message: error.localizedDescription)
    }

    func perform(_ action: () throws -> Void) {
        do { try action() } catch { report(error) }
    }

    func add() { if editor == nil { editor = repo?.draft() } }
    func addEvent(day: String? = nil) { if eventEditor == nil { eventEditor = repo?.draftEvent(day: day) } }

    @discardableResult
    func saveQuickNote(_ text: String) -> Bool {
        guard let repo else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let note = repo.draftNote(title: "Quick Note — \(repo.today)", plainText: trimmed, tags: ["quick"])
        perform { try repo.saveNote(note) }
        return notice == nil
    }

    func refresh() {
        repo?.refreshDay()
        reconcile()
        if let repo, !testing {
            AutoBackupManager.runIfNeeded(repo: repo, preferences: preferences)
        }
        syncIsland()
    }

    func syncIsland() {
        island.sync(state: self)
    }

    func reconcile(ask: Bool = false) {
        guard !testing, repo != nil else { return }
        needsReconciliation = true
        shouldAsk = shouldAsk || ask
        guard !reconciling else { return }
        reconciling = true
        Task {
            while needsReconciliation {
                needsReconciliation = false
                let ask = shouldAsk
                shouldAsk = false
                await syncReminders(ask: ask)
            }
            reconciling = false
        }
    }

    func syncReminders(ask: Bool) async {
        guard let repo else { return }
        var warning: String?
        reminderStatus = await notifications.status()
        if ask && reminderStatus == .notDetermined {
            do { try await notifications.request() }
            catch { warning = "Hibi couldn’t request notification permission. \(error.localizedDescription)" }
            reminderStatus = await notifications.status()
        }
        let plan = ReminderPlan(
            habits: repo.habits,
            analytics: repo.analytics,
            today: repo.today,
            windDown: (preferences.eveningWindDownEnabled, preferences.eveningWindDownHour, preferences.eveningWindDownMinute)
        )
        reminderSkipped = plan.skipped
        let allowed = [.authorized, .provisional].contains(reminderStatus)
        let desired = allowed ? plan.requests : []
        let owned = await notifications.pending().filter {
            $0.identifier.hasPrefix(ReminderPlan.prefix) || $0.identifier == ReminderPlan.windDownID
        }
        let pending = Dictionary(uniqueKeysWithValues: owned.map { ($0.identifier, $0) })
        let desiredIDs = Set(desired.map(\.id))
        notifications.remove(owned.map(\.identifier).filter { !desiredIDs.contains($0) })
        for spec in desired {
            let existing = pending[spec.id]?.trigger as? UNCalendarNotificationTrigger
            if existing?.dateComponents.hour == spec.hour && existing?.dateComponents.minute == spec.minute &&
                existing?.dateComponents.weekday == spec.weekday && existing?.repeats == true { continue }
            do { try await notifications.add(spec) }
            catch {
                notifications.remove([spec.id])
                warning = "Some reminders couldn’t be scheduled. \(error.localizedDescription)"
            }
        }
        reminderWarning = warning
    }
}
