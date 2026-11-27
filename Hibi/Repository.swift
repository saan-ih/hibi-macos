import Foundation
import Observation
import SwiftData

@MainActor @Observable
final class Repository {
    let container: ModelContainer
    private let context: ModelContext
    private let clock: () -> Date
    private let calendar: () -> LocalDays
    private let beforeSave: () throws -> Void
    private var storedHabits: [StoredHabit] = []
    private var storedRevisions: [StoredRevision] = []
    private var storedCompletions: [StoredCompletion] = []
    private var storedEvents: [StoredEvent] = []
    private var storedNotes: [StoredNote] = []
    private var storedFocusSessions: [StoredFocusSession] = []
    private var storedCheckIns: [StoredDailyCheckIn] = []
    private(set) var habits: [HabitRecord] = []
    private(set) var revisions: [RevisionRecord] = []
    private(set) var completions: [CompletionRecord] = []
    private(set) var events: [EventRecord] = []
    private(set) var notes: [NoteRecord] = []
    private(set) var focusSessions: [FocusSessionRecord] = []
    private(set) var dailyCheckIns: [DailyCheckInRecord] = []
    private(set) var analytics: Analytics
    private(set) var days: LocalDays
    private(set) var today: String

    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema([
            StoredHabit.self,
            StoredRevision.self,
            StoredCompletion.self,
            StoredEvent.self,
            StoredNote.self,
            StoredFocusSession.self,
            StoredDailyCheckIn.self
        ])
        let config = if let url { ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none) }
            else { ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory, cloudKitDatabase: .none) }
        return try ModelContainer(for: schema, configurations: config)
    }

    init(container: ModelContainer, clock: @escaping () -> Date = Date.init,
         calendar: @escaping () -> LocalDays = { LocalDays() }, beforeSave: @escaping () throws -> Void = {}) throws {
        self.container = container
        context = container.mainContext
        context.autosaveEnabled = false
        self.clock = clock
        self.calendar = calendar
        self.beforeSave = beforeSave
        let days = calendar()
        self.days = days
        today = days.key(clock())
        analytics = Analytics(days: days, revisions: [], completions: [])
        storedHabits = try context.fetch(FetchDescriptor<StoredHabit>())
        storedRevisions = try context.fetch(FetchDescriptor<StoredRevision>())
        storedCompletions = try context.fetch(FetchDescriptor<StoredCompletion>())
        storedEvents = try context.fetch(FetchDescriptor<StoredEvent>())
        storedNotes = try context.fetch(FetchDescriptor<StoredNote>())
        storedFocusSessions = try context.fetch(FetchDescriptor<StoredFocusSession>())
        storedCheckIns = try context.fetch(FetchDescriptor<StoredDailyCheckIn>())
        publish()
    }

    private func publish() {
        habits = storedHabits.map(\.record).sorted {
            ($0.sortOrder, $0.createdAt, $0.id.uuidString) < ($1.sortOrder, $1.createdAt, $1.id.uuidString)
        }
        revisions = storedRevisions.map(\.record)
        completions = storedCompletions.map(\.record)
        events = storedEvents.map(\.record).sorted {
            ($0.dayKey, $0.isAllDay ? 0 : 1, $0.startMinutes, $0.title, $0.id.uuidString)
                < ($1.dayKey, $1.isAllDay ? 0 : 1, $1.startMinutes, $1.title, $1.id.uuidString)
        }
        notes = storedNotes.map(\.record).sorted {
            if $0.isPinned != $1.isPinned { return $0.isPinned && !$1.isPinned }
            return $0.updatedAt > $1.updatedAt
        }
        focusSessions = storedFocusSessions.map(\.record).sorted { $0.completedAt > $1.completedAt }
        dailyCheckIns = storedCheckIns.map(\.record).sorted { $0.dayKey > $1.dayKey }
        analytics = Analytics(days: days, revisions: revisions, completions: completions)
    }

    func refreshDay() {
        let calendar = calendar()
        let day = calendar.key(clock())
        guard day != today || calendar.calendar.timeZone != days.calendar.timeZone else { return }
        days = calendar
        today = day
        analytics = Analytics(days: days, revisions: revisions, completions: completions)
    }

    var nextMidnight: Date {
        let now = clock()
        return days.calendar.dateInterval(of: .day, for: now)?.end ?? now.addingTimeInterval(60)
    }

    var active: [HabitRecord] { habits.filter { !$0.archived } }
    var todayHabits: [HabitRecord] {
        let weekday = days.weekday(today)
        return habits.filter { !$0.archived &&
            (analytics.scheduled($0.id, today, weekday: weekday) || analytics.isComplete($0.id, today)) }
    }

    func draft() -> HabitRecord { HabitRecord(createdAt: clock(), createdDay: today) }

    func draftEvent(day: String? = nil) -> EventRecord {
        EventRecord(dayKey: day ?? today, createdAt: clock())
    }

    func events(on day: String) -> [EventRecord] {
        events.filter { $0.dayKey == day }
    }

    func saveEvent(_ draft: EventRecord) throws {
        refreshDay()
        var record = draft
        guard days.date(record.dayKey) != nil else { throw HibiError("Choose a valid date.") }
        if let issue = EventOptions.issue(record) { throw HibiError(issue) }
        record.title = record.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = storedEvents.first(where: { $0.id == record.id }) {
            record.createdAt = existing.record.createdAt
            try commit { existing.record = record }
        } else {
            record.createdAt = clock()
            let model = StoredEvent(record)
            try commit({ context.insert(model) }, then: { storedEvents.append(model) })
        }
    }

    func deleteEvent(_ id: UUID) throws {
        try commit({
            storedEvents.filter { $0.id == id }.forEach { context.delete($0) }
        }, then: {
            storedEvents.removeAll { $0.id == id }
        })
    }

    // MARK: - Notes & Journal

    func draftNote(title: String = "", plainText: String = "", tags: [String] = [], dayKey: String? = nil) -> NoteRecord {
        let now = clock()
        let attr = NSAttributedString(string: plainText)
        let rtf = (try? attr.data(from: NSRange(location: 0, length: attr.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtfd])) ?? Data()
        return NoteRecord(
            title: title,
            rtfData: rtf,
            plainText: plainText,
            tags: tags,
            isPinned: false,
            dayKey: dayKey ?? today,
            createdAt: now,
            updatedAt: now
        )
    }

    func saveNote(_ draft: NoteRecord) throws {
        refreshDay()
        var record = draft
        record.updatedAt = clock()
        if let existing = storedNotes.first(where: { $0.id == record.id }) {
            record.createdAt = existing.record.createdAt
            try commit { existing.record = record }
        } else {
            record.createdAt = clock()
            let model = StoredNote(record)
            try commit({ context.insert(model) }, then: { storedNotes.append(model) })
        }
    }

    func deleteNote(_ id: UUID) throws {
        try commit({
            storedNotes.filter { $0.id == id }.forEach { context.delete($0) }
        }, then: {
            storedNotes.removeAll { $0.id == id }
        })
    }

    // MARK: - Focus Sessions

    func logFocusSession(minutes: Int, mode: String, habitID: UUID?) throws {
        refreshDay()
        let session = FocusSessionRecord(
            dayKey: today,
            minutes: max(1, minutes),
            mode: mode,
            habitID: habitID,
            completedAt: clock()
        )
        let model = StoredFocusSession(session)
        try commit({ context.insert(model) }, then: { storedFocusSessions.append(model) })
    }

    // MARK: - Daily Check-ins & Rest Days

    var restDays: Set<String> {
        Set(dailyCheckIns.filter(\.isRestDay).map(\.dayKey))
    }

    func checkIn(for day: String? = nil) -> DailyCheckInRecord {
        let key = day ?? today
        return dailyCheckIns.first { $0.dayKey == key } ?? DailyCheckInRecord(dayKey: key)
    }

    func saveCheckIn(_ record: DailyCheckInRecord) throws {
        refreshDay()
        if let existing = storedCheckIns.first(where: { $0.dayKey == record.dayKey }) {
            try commit { existing.record = record }
        } else {
            let model = StoredDailyCheckIn(record)
            try commit({ context.insert(model) }, then: { storedCheckIns.append(model) })
        }
    }

    private func commit(_ changes: () -> Void, then update: () -> Void = {}) throws {
        changes()
        do {
            try beforeSave()
            try context.save()
        } catch {
            context.rollback()
            throw HibiError("Hibi couldn’t save changes. Check available disk space and try again. \(error.localizedDescription)")
        }
        update()
        publish()
    }

    func save(_ draft: HabitRecord, mask: Int) throws {
        refreshDay()
        var record = draft
        if let issue = HabitOptions.issue(record, mask: mask) { throw HibiError(issue) }
        record.name = record.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let existing = storedHabits.first(where: { $0.id == record.id }) {
            guard let latest = analytics.revisions[record.id]?.last else { throw HibiError("This habit’s schedule is missing.") }
            record.createdAt = existing.record.createdAt
            record.createdDay = existing.record.createdDay
            record.sortOrder = existing.record.sortOrder
            record.archived = existing.record.archived
            if latest.weekdaysMask == mask {
                try commit { existing.record = record }
            } else {
                try changeSchedule(existing, record, mask: mask)
            }
        } else {
            record.createdAt = clock()
            record.createdDay = today
            record.sortOrder = active.count
            record.archived = false
            let habit = StoredHabit(record)
            let revision = StoredRevision(RevisionRecord(habitID: record.id, effectiveDay: today, weekdaysMask: mask, active: true))
            try commit({
                for (index, active) in activeModels.enumerated() { active.record.sortOrder = index }
                context.insert(habit)
                context.insert(revision)
            }, then: {
                storedHabits.append(habit)
                storedRevisions.append(revision)
            })
        }
    }

    private func changeSchedule(_ habit: StoredHabit, _ record: HabitRecord, mask: Int) throws {
        guard today >= record.createdDay else { throw HibiError("The local date is earlier than this habit’s creation date.") }
        var revision = RevisionRecord(habitID: record.id, effectiveDay: today, weekdaysMask: mask, active: !record.archived)
        let existing = storedRevisions.first { $0.record.habitID == record.id && $0.record.effectiveDay == today }
        let inserted = existing == nil ? StoredRevision(revision) : nil
        let latest = analytics.revisions[record.id]?.last
        var updated = record
        if let latest, latest.effectiveDay > today {
            updated.archived = !latest.active
        }
        try commit({
            habit.record = updated
            if let existing {
                revision.id = existing.id
                existing.record = revision
            }
            if let inserted { context.insert(inserted) }
        }, then: {
            if let inserted { storedRevisions.append(inserted) }
        })
    }

    func archive(_ id: UUID, archived: Bool) throws {
        refreshDay()
        guard let habit = storedHabits.first(where: { $0.id == id }),
              let revision = analytics.revisions[id]?.last else { throw HibiError("The habit is no longer available.") }
        guard revision.effectiveDay <= today else { throw HibiError("This habit has a schedule change dated after today. Try again on \(revision.effectiveDay).") }
        var updated = habit.record
        updated.archived = archived
        try changeSchedule(habit, updated, mask: revision.weekdaysMask)
    }

    private var activeModels: [StoredHabit] {
        let byID = Dictionary(uniqueKeysWithValues: storedHabits.map { ($0.id, $0) })
        return active.compactMap { byID[$0.id] }
    }

    func move(_ id: UUID, by distance: Int) throws {
        var order = activeModels
        guard let index = order.firstIndex(where: { $0.id == id }), order.indices.contains(index + distance) else { return }
        order.swapAt(index, index + distance)
        try commit {
            for (index, habit) in order.enumerated() { habit.record.sortOrder = index }
        }
    }

    func toggle(_ id: UUID, day: String) throws {
        refreshDay()
        guard days.date(day) != nil, day <= today, let habit = habits.first(where: { $0.id == id }),
              day >= habit.createdDay else { throw HibiError("Choose a date between the habit’s creation and today.") }
        if let existing = storedCompletions.first(where: { $0.record.habitID == id && $0.record.dayKey == day }) {
            try commit({ context.delete(existing) }, then: { storedCompletions.removeAll { $0 === existing } })
        } else {
            let record = StoredCompletion(CompletionRecord(habitID: id, dayKey: day, completedAt: clock()))
            try commit({ context.insert(record) }, then: { storedCompletions.append(record) })
        }
    }

    func delete(_ id: UUID) throws {
        try commit({
            storedHabits.filter { $0.id == id }.forEach { context.delete($0) }
            storedRevisions.filter { $0.record.habitID == id }.forEach { context.delete($0) }
            storedCompletions.filter { $0.record.habitID == id }.forEach { context.delete($0) }
        }, then: {
            storedHabits.removeAll { $0.id == id }
            storedRevisions.removeAll { $0.record.habitID == id }
            storedCompletions.removeAll { $0.record.habitID == id }
        })
    }

    func backup(_ preferences: Preferences) -> Backup {
        Backup(
            exportedAt: clock(),
            habits: habits,
            scheduleRevisions: revisions,
            completions: completions,
            events: events,
            notes: notes,
            focusSessions: focusSessions,
            dailyCheckIns: dailyCheckIns,
            preferences: preferences
        )
    }

    func replace(with backup: Backup) throws {
        let oldHabits = Dictionary(uniqueKeysWithValues: storedHabits.map { ($0.id, $0) })
        var nextHabits: [StoredHabit] = []
        var nextRevisions: [StoredRevision] = []
        var nextCompletions: [StoredCompletion] = []
        var nextEvents: [StoredEvent] = []
        var nextNotes: [StoredNote] = []
        var nextFocus: [StoredFocusSession] = []
        var nextCheckIns: [StoredDailyCheckIn] = []
        try commit({
            let habitIDs = Set(backup.habits.map(\.id))
            let revisionIDs = Set(backup.scheduleRevisions.map(\.id))
            let completionIDs = Set(backup.completions.map(\.id))
            let eventIDs = Set(backup.events.map(\.id))
            let noteIDs = Set(backup.notes.map(\.id))
            let focusIDs = Set(backup.focusSessions.map(\.id))
            let checkInDays = Set(backup.dailyCheckIns.map(\.dayKey))
            let revisionsByID = Dictionary(uniqueKeysWithValues: storedRevisions.map { ($0.id, $0) })
            let completionsByID = Dictionary(uniqueKeysWithValues: storedCompletions.map { ($0.id, $0) })
            let eventsByID = Dictionary(uniqueKeysWithValues: storedEvents.map { ($0.id, $0) })
            let notesByID = Dictionary(uniqueKeysWithValues: storedNotes.map { ($0.id, $0) })
            let focusByID = Dictionary(uniqueKeysWithValues: storedFocusSessions.map { ($0.id, $0) })
            let checkInsByDay = Dictionary(uniqueKeysWithValues: storedCheckIns.map { ($0.dayKey, $0) })
            storedHabits.filter { !habitIDs.contains($0.id) }.forEach { context.delete($0) }
            storedRevisions.filter { !revisionIDs.contains($0.id) }.forEach { context.delete($0) }
            storedCompletions.filter { !completionIDs.contains($0.id) }.forEach { context.delete($0) }
            storedEvents.filter { !eventIDs.contains($0.id) }.forEach { context.delete($0) }
            storedNotes.filter { !noteIDs.contains($0.id) }.forEach { context.delete($0) }
            storedFocusSessions.filter { !focusIDs.contains($0.id) }.forEach { context.delete($0) }
            storedCheckIns.filter { !checkInDays.contains($0.dayKey) }.forEach { context.delete($0) }
            for record in backup.habits {
                let model = oldHabits[record.id] ?? StoredHabit(record)
                if oldHabits[record.id] == nil { context.insert(model) }
                model.record = record
                nextHabits.append(model)
            }
            for record in backup.scheduleRevisions {
                let key = "\(record.habitID.uuidString.lowercased()):\(record.effectiveDay)"
                let model = revisionsByID[record.id] ?? StoredRevision(record)
                if revisionsByID[record.id] == nil { context.insert(model) }
                model.key = key
                model.record = record
                nextRevisions.append(model)
            }
            for record in backup.completions {
                let model = completionsByID[record.id] ?? StoredCompletion(record)
                if completionsByID[record.id] == nil { context.insert(model) }
                model.key = record.uniqueKey
                model.record = record
                nextCompletions.append(model)
            }
            for record in backup.events {
                let model = eventsByID[record.id] ?? StoredEvent(record)
                if eventsByID[record.id] == nil { context.insert(model) }
                model.record = record
                nextEvents.append(model)
            }
            for record in backup.notes {
                let model = notesByID[record.id] ?? StoredNote(record)
                if notesByID[record.id] == nil { context.insert(model) }
                model.record = record
                nextNotes.append(model)
            }
            for record in backup.focusSessions {
                let model = focusByID[record.id] ?? StoredFocusSession(record)
                if focusByID[record.id] == nil { context.insert(model) }
                model.record = record
                nextFocus.append(model)
            }
            for record in backup.dailyCheckIns {
                let model = checkInsByDay[record.dayKey] ?? StoredDailyCheckIn(record)
                if checkInsByDay[record.dayKey] == nil { context.insert(model) }
                model.record = record
                nextCheckIns.append(model)
            }
        }, then: {
            storedHabits = nextHabits
            storedRevisions = nextRevisions
            storedCompletions = nextCompletions
            storedEvents = nextEvents
            storedNotes = nextNotes
            storedFocusSessions = nextFocus
            storedCheckIns = nextCheckIns
        })
    }

    func reset() throws {
        try replace(with: Backup(exportedAt: clock(), habits: [], scheduleRevisions: [], completions: [], preferences: Preferences()))
    }
}
