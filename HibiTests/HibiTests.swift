import Foundation
import Testing
import UserNotifications
@testable import Hibi

@MainActor
struct HibiTests {
    let days = LocalDays(zone: TimeZone(secondsFromGMT: 0) ?? .current)

    private func repository(_ day: String = "2026-11-23", fail: @escaping () throws -> Void = {}) throws -> Repository {
        let date = try #require(days.date(day))
        return try Repository(container: Repository.makeContainer(inMemory: true), clock: { date }, calendar: { days }, beforeSave: fail)
    }

    private func add(_ name: String, to repo: Repository, mask: Int = 127) throws -> HabitRecord {
        var habit = repo.draft()
        habit.name = name
        try repo.save(habit, mask: mask)
        return try #require(repo.habits.first { $0.id == habit.id })
    }

    @Test func validationAndOrder() throws {
        let repo = try repository()
        #expect(throws: HibiError.self) { try repo.save(repo.draft(), mask: 127) }
        #expect(throws: HibiError.self) { try add(String(repeating: "x", count: 61), to: repo) }
        let first = try add(" Read ", to: repo)
        let second = try add("Walk", to: repo)
        #expect(first.name == "Read")
        try repo.move(second.id, by: -1)
        #expect(repo.active.map(\.id) == [second.id, first.id])
        let reopened = try Repository(container: repo.container)
        #expect(reopened.active.map(\.id) == [second.id, first.id])
    }

    @Test func togglePersistenceAndDelete() throws {
        let repo = try repository()
        let habit = try add("Read", to: repo)
        try repo.toggle(habit.id, day: repo.today)
        let reopened = try Repository(container: repo.container, clock: { days.date(repo.today) ?? .distantPast }, calendar: { days })
        #expect(reopened.completions.count == 1)
        try reopened.toggle(habit.id, day: repo.today)
        #expect(reopened.completions.isEmpty)
        try reopened.toggle(habit.id, day: repo.today)
        try reopened.delete(habit.id)
        #expect(reopened.habits.isEmpty && reopened.revisions.isEmpty && reopened.completions.isEmpty)
    }

    @Test func streakAndNoOpportunities() throws {
        let monday = "2026-11-23"
        let wednesday = "2026-11-25"
        let friday = "2026-11-27"
        let saturday = "2026-11-28"
        let habit = HabitRecord(name: "Read", createdAt: try #require(days.date(monday)), createdDay: monday)
        let revision = RevisionRecord(habitID: habit.id, effectiveDay: monday, weekdaysMask: 21, active: true)
        let completions = try [monday, wednesday].map { day in
            CompletionRecord(habitID: habit.id, dayKey: day, completedAt: try #require(days.date(day)))
        }
        let analytics = Analytics(days: days, revisions: [revision], completions: completions)
        #expect(analytics.streak(habit, today: friday) == (2, 2))
        #expect(analytics.streak(habit, today: saturday) == (0, 2))
        #expect(analytics.progress([habit.id], saturday).rate == nil)
        #expect(analytics.progress([habit.id], monday).rate == 1)
    }

    @Test func civilDayMath() throws {
        let la = LocalDays(zone: try #require(TimeZone(identifier: "America/Los_Angeles")))
        #expect(la.offset("2024-02-28", by: 1) == "2024-02-29")
        #expect(la.offset("2024-12-31", by: 1) == "2025-01-01")
        #expect(la.offset("2026-03-08", by: 1) == "2026-03-09")
        #expect(la.weekday("2026-03-09") == 0)
        #expect(la.date("2026-02-29") == nil)
        #expect(la.date("2026-2-09") == nil)
    }

    @Test func revisionsAndTravel() throws {
        var now = try #require(days.date("2026-11-23"))
        var local = days
        let repo = try Repository(container: Repository.makeContainer(inMemory: true), clock: { now }, calendar: { local })
        let habit = try add("Walk", to: repo)
        try repo.toggle(habit.id, day: repo.today)
        now = try #require(days.date("2026-11-24"))
        repo.refreshDay()
        try repo.toggle(habit.id, day: repo.today)
        try repo.archive(habit.id, archived: true)
        #expect(repo.analytics.progress([habit.id], repo.today) == DayProgress(complete: 1, eligible: 1))
        now = try #require(days.date("2026-11-25"))
        repo.refreshDay()
        try repo.archive(habit.id, archived: false)
        #expect(repo.revisions.count == 3)
        #expect(repo.analytics.revision(habit.id, "2026-11-24")?.active == false)
        local = LocalDays(zone: try #require(TimeZone(secondsFromGMT: 14 * 3600)))
        repo.refreshDay()
        #expect(repo.today == "2026-11-26")
        #expect(Set(repo.completions.map(\.dayKey)) == ["2026-11-23", "2026-11-24"])
        #expect(throws: HibiError.self) { try repo.toggle(habit.id, day: "2026-11-27") }
    }

    @Test func backupReplacementAndRejection() throws {
        let repo = try repository()
        let habit = try add("=SUM(1,2)", to: repo)
        try repo.toggle(habit.id, day: repo.today)
        let backup = repo.backup(Preferences(theme: .dark, menuBarVisible: false))
        let data = try BackupCodec.encode(backup)
        let (decoded, future) = try BackupCodec.read(data, days: days, today: repo.today)
        #expect(decoded.habits == backup.habits)
        #expect(decoded.scheduleRevisions == backup.scheduleRevisions)
        #expect(decoded.completions.map(\.id) == backup.completions.map(\.id))
        #expect(decoded.preferences == backup.preferences)
        #expect(future == 0)
        #expect(String(decoding: BackupCodec.csv(decoded), as: UTF8.self).contains("\"'=SUM(1,2)\""))
        try repo.replace(with: decoded)
        var replacement = decoded
        replacement.completions[0].id = UUID()
        try repo.replace(with: replacement)
        #expect(repo.completions.map(\.id) == replacement.completions.map(\.id))
        try repo.reset()
        #expect(repo.habits.isEmpty && repo.revisions.isEmpty && repo.completions.isEmpty)
        try repo.replace(with: decoded)
        #expect(repo.completions.map(\.id) == backup.completions.map(\.id))

        var invalid = decoded
        invalid.completions += decoded.completions
        let duplicates = try BackupCodec.encode(invalid)
        #expect(throws: HibiError.self) { try BackupCodec.read(duplicates, days: days, today: repo.today) }
        invalid = decoded
        invalid.habits = []
        let orphans = try BackupCodec.encode(invalid)
        #expect(throws: HibiError.self) { try BackupCodec.read(orphans, days: days, today: repo.today) }
        invalid = decoded
        invalid.schemaVersion = 2
        let version = try BackupCodec.encode(invalid)
        #expect(throws: HibiError.self) { try BackupCodec.read(version, days: days, today: repo.today) }
        #expect(repo.habits == decoded.habits)
    }

    @Test func failedSaveDoesNotPublish() throws {
        var fail = false
        let repo = try repository { if fail { throw HibiError("Injected write failure") } }
        let habit = try add("Read", to: repo)
        fail = true
        #expect(throws: HibiError.self) { try repo.toggle(habit.id, day: repo.today) }
        #expect(!repo.analytics.isComplete(habit.id, repo.today))
        fail = false
        try repo.toggle(habit.id, day: repo.today)
        #expect(repo.completions.count == 1)
        fail = true
        #expect(throws: HibiError.self) { try repo.delete(habit.id) }
        #expect(repo.habits.count == 1 && repo.completions.count == 1)
    }

    @Test func reminderBudget() throws {
        let repo = try repository()
        for i in 0..<10 {
            var habit = repo.draft()
            habit.name = "Habit \(i)"
            habit.reminderEnabled = true
            try repo.save(habit, mask: 127)
        }
        let plan = ReminderPlan(habits: repo.habits, analytics: repo.analytics, today: repo.today)
        #expect(plan.requests.count == 56)
        #expect(plan.skipped.count == 2)
        #expect(plan.requests.first?.weekday == 2)
        #expect(plan.requests[6].weekday == 1)
    }

    @Test func notificationPermissionEditAndReset() async throws {
        let client = RecordingNotifications()
        let state = AppState(arguments: ["-ui-testing"], notifications: client)
        let repo = try #require(state.repo)
        var habit = repo.draft()
        habit.name = "Read"
        habit.reminderEnabled = true
        try repo.save(habit, mask: 1)
        client.requests = [UNNotificationRequest(identifier: "unrelated", content: UNMutableNotificationContent(), trigger: nil)]
        await state.syncReminders(ask: true)
        #expect(client.permissionsRequested == 1)
        #expect(state.reminderStatus == .denied)
        #expect(client.requests.map(\.identifier) == ["unrelated"])

        client.permission = .authorized
        await state.syncReminders(ask: false)
        #expect(client.requests.count == 2)
        habit.reminderHour = 18
        try repo.save(habit, mask: 2)
        await state.syncReminders(ask: false)
        let owned = try #require(client.requests.first { $0.identifier.hasPrefix(ReminderPlan.prefix) })
        let trigger = try #require(owned.trigger as? UNCalendarNotificationTrigger)
        #expect(trigger.dateComponents.weekday == 3)
        #expect(trigger.dateComponents.hour == 18)

        try repo.reset()
        await state.syncReminders(ask: false)
        #expect(client.requests.map(\.identifier) == ["unrelated"])
    }

    @Test func annualAnalyticsWith36500Logs() throws {
        let today = "2026-11-27"
        let start = try #require(days.offset(today, by: -364))
        let date = try #require(days.date(start))
        let dates = (0..<365).compactMap { days.offset(start, by: $0) }
        let habits = (0..<100).map { HabitRecord(name: "Habit \($0)", createdAt: date, createdDay: start) }
        let revisions = habits.map { RevisionRecord(habitID: $0.id, effectiveDay: start, weekdaysMask: 127, active: true) }
        let logs = habits.flatMap { habit in dates.map { CompletionRecord(habitID: habit.id, dayKey: $0, completedAt: date) } }
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            let analytics = Analytics(days: days, revisions: revisions, completions: logs)
            let ids = habits.map(\.id)
            let total = dates.reduce(0) { $0 + analytics.progress(ids, $1).complete }
            #expect(total == 36_500)
        }
        print("Annual analytics with 36,500 logs: \(elapsed)")
    }

    @Test func pomodoroLifecycleAndSessions() throws {
        var now = try #require(days.date("2026-11-27"))
        let suiteName = "com.example.hibi.pomodoro.test.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let timer = PomodoroTimer(defaults: defaults, clock: { now }, days: days)
        timer.playSoundOnFinish = false
        timer.updateDurations(focus: 1, shortBreak: 1, longBreak: 2)
        #expect(timer.phase == .focus)
        #expect(timer.remainingSeconds == 60)
        #expect(timer.formattedRemaining == "01:00")

        timer.start()
        #expect(timer.isRunning)
        now = now.addingTimeInterval(20)
        timer.tick(now: now)
        #expect(timer.remainingSeconds == 40)

        timer.pause()
        #expect(!timer.isRunning)
        now = now.addingTimeInterval(30)
        timer.tick(now: now)
        #expect(timer.remainingSeconds == 40)

        timer.start()
        now = now.addingTimeInterval(40)
        timer.tick(now: now)
        #expect(!timer.isRunning)
        #expect(timer.completedFocusSessionsToday == 1)
        #expect(timer.completedFocusMinutesToday == 1)
        #expect(timer.phase == .shortBreak)
        #expect(timer.justCompletedPhase == .focus)

        timer.skip()
        #expect(timer.phase == .focus)
        timer.reset()
        #expect(timer.remainingSeconds == 60)
    }

    @Test func calendarEventCRUDAndBackupCompatibility() throws {
        let repo = try repository("2026-11-27")
        var invalid = repo.draftEvent(day: "2026-11-27")
        invalid.title = "   "
        #expect(throws: HibiError.self) { try repo.saveEvent(invalid) }

        var badTime = repo.draftEvent(day: "2026-11-27")
        badTime.title = "Meeting"
        badTime.startMinutes = 600
        badTime.endMinutes = 540
        #expect(throws: HibiError.self) { try repo.saveEvent(badTime) }

        var event = repo.draftEvent(day: "2026-11-27")
        event.title = "  Deep Work  "
        event.startMinutes = 540
        event.endMinutes = 630
        event.colorToken = "matcha"
        try repo.saveEvent(event)

        #expect(repo.events(on: "2026-11-27").count == 1)
        #expect(repo.events(on: "2026-11-27").first?.title == "Deep Work")

        let data = try BackupCodec.encode(repo.backup(Preferences()))
        let (decoded, _) = try BackupCodec.read(data, days: days, today: "2026-11-27")
        #expect(decoded.events.count == 1)
        #expect(decoded.events.first?.title == "Deep Work")

        try repo.deleteEvent(event.id)
        #expect(repo.events(on: "2026-11-27").isEmpty)
    }

    @Test func notesFlowmodoroAndRestDays() throws {
        let repo = try repository("2026-11-27")
        var note = repo.draftNote(title: "Morning Reflection", plainText: "Quiet start.", tags: ["journal"])
        try repo.saveNote(note)
        #expect(repo.notes.count == 1)

        note.isPinned = true
        try repo.saveNote(note)
        #expect(repo.notes.first?.isPinned == true)

        try repo.logFocusSession(minutes: 25, mode: "pomodoro", habitID: nil)
        #expect(repo.focusSessions.count == 1)

        var checkIn = repo.checkIn(for: "2026-11-27")
        checkIn.intention = "Stay calm"
        checkIn.mood = .calm
        checkIn.isRestDay = true
        try repo.saveCheckIn(checkIn)
        #expect(repo.restDays.contains("2026-11-27"))

        let md = NoteExporter.markdown(title: note.title, plainText: note.plainText, tags: note.tags)
        let mdText = String(decoding: md, as: UTF8.self)
        #expect(mdText.contains("# Morning Reflection"))
        #expect(mdText.contains("#journal"))

        try repo.deleteNote(note.id)
        #expect(repo.notes.isEmpty)
    }

    @Test func backupRejectsDuplicateCheckInAndEscapesICS() throws {
        let now = try #require(days.date("2026-11-27"))
        let backup = Backup(
            exportedAt: now,
            habits: [],
            scheduleRevisions: [],
            completions: [],
            dailyCheckIns: [
                DailyCheckInRecord(dayKey: "2026-11-27", intention: "A"),
                DailyCheckInRecord(dayKey: "2026-11-27", intention: "B")
            ],
            preferences: Preferences()
        )
        let data = try BackupCodec.encode(backup)
        #expect(throws: HibiError.self) {
            _ = try BackupCodec.read(data, days: days, today: "2026-11-27")
        }

        let event = EventRecord(
            title: "Rent, Utilities; Bank",
            notes: "Line 1\nLine 2",
            dayKey: "2026-11-27",
            createdAt: now
        )
        let ics = String(decoding: EventOptions.ics([event]), as: UTF8.self)
        #expect(ics.contains("SUMMARY:Rent\\, Utilities\\; Bank"))
        #expect(ics.contains("DESCRIPTION:Line 1\\nLine 2"))
    }
}

@MainActor
private final class RecordingNotifications: NotificationClient {
    var permission: UNAuthorizationStatus = .notDetermined
    var permissionsRequested = 0
    var requests: [UNNotificationRequest] = []

    func status() async -> UNAuthorizationStatus { permission }

    func request() async throws {
        permissionsRequested += 1
        permission = .denied
    }

    func pending() async -> [UNNotificationRequest] { requests }
    func remove(_ ids: [String]) { requests.removeAll { ids.contains($0.identifier) } }

    func add(_ spec: ReminderSpec) async throws {
        remove([spec.id])
        let trigger = UNCalendarNotificationTrigger(
            dateMatching: DateComponents(hour: spec.hour, minute: spec.minute, weekday: spec.weekday),
            repeats: true
        )
        requests.append(UNNotificationRequest(identifier: spec.id, content: UNMutableNotificationContent(), trigger: trigger))
    }
}
