import Foundation

struct Backup: Codable {
    var schemaVersion = 1
    var exportedAt: Date
    var habits: [HabitRecord]
    var scheduleRevisions: [RevisionRecord]
    var completions: [CompletionRecord]
    var events: [EventRecord] = []
    var notes: [NoteRecord] = []
    var focusSessions: [FocusSessionRecord] = []
    var dailyCheckIns: [DailyCheckInRecord] = []
    var preferences: Preferences

    enum CodingKeys: String, CodingKey {
        case schemaVersion, exportedAt, habits, scheduleRevisions, completions, events, notes, focusSessions, dailyCheckIns, preferences
    }

    init(
        schemaVersion: Int = 1,
        exportedAt: Date,
        habits: [HabitRecord],
        scheduleRevisions: [RevisionRecord],
        completions: [CompletionRecord],
        events: [EventRecord] = [],
        notes: [NoteRecord] = [],
        focusSessions: [FocusSessionRecord] = [],
        dailyCheckIns: [DailyCheckInRecord] = [],
        preferences: Preferences
    ) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.habits = habits
        self.scheduleRevisions = scheduleRevisions
        self.completions = completions
        self.events = events
        self.notes = notes
        self.focusSessions = focusSessions
        self.dailyCheckIns = dailyCheckIns
        self.preferences = preferences
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        exportedAt = try container.decode(Date.self, forKey: .exportedAt)
        habits = try container.decode([HabitRecord].self, forKey: .habits)
        scheduleRevisions = try container.decode([RevisionRecord].self, forKey: .scheduleRevisions)
        completions = try container.decode([CompletionRecord].self, forKey: .completions)
        events = try container.decodeIfPresent([EventRecord].self, forKey: .events) ?? []
        notes = try container.decodeIfPresent([NoteRecord].self, forKey: .notes) ?? []
        focusSessions = try container.decodeIfPresent([FocusSessionRecord].self, forKey: .focusSessions) ?? []
        dailyCheckIns = try container.decodeIfPresent([DailyCheckInRecord].self, forKey: .dailyCheckIns) ?? []
        preferences = try container.decode(Preferences.self, forKey: .preferences)
    }
}

struct HibiError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum BackupCodec {
    static let byteLimit = 20_000_000

    static func encode(_ backup: Backup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true)))
        }
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(backup)
    }

    static func read(_ data: Data, days: LocalDays, today: String) throws -> (Backup, Int) {
        guard data.count <= byteLimit else { throw HibiError("Choose a Hibi backup smaller than 20 MB.") }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date.ISO8601FormatStyle(includingFractionalSeconds: true).parse(text) { return date }
            return try Date.ISO8601FormatStyle().parse(text)
        }
        let backup = try decoder.decode(Backup.self, from: data)
        let habits = backup.habits
        let revisions = backup.scheduleRevisions
        let completions = backup.completions
        let events = backup.events
        let notes = backup.notes
        let focusSessions = backup.focusSessions
        let dailyCheckIns = backup.dailyCheckIns
        guard backup.schemaVersion == 1, backup.preferences.backupVersion == 1 else {
            throw HibiError("This backup uses an unsupported schema version.")
        }
        guard habits.count + revisions.count + completions.count + events.count + notes.count + focusSessions.count + dailyCheckIns.count <= 100_000 else {
            throw HibiError("This backup exceeds the 100,000 record limit.")
        }
        guard Set(habits.map(\.id)).count == habits.count,
              Set(revisions.map(\.id)).count == revisions.count,
              Set(completions.map(\.id)).count == completions.count,
              Set(completions.map(\.uniqueKey)).count == completions.count,
              Set(events.map(\.id)).count == events.count,
              Set(notes.map(\.id)).count == notes.count,
              Set(focusSessions.map(\.id)).count == focusSessions.count,
              Set(dailyCheckIns.map(\.dayKey)).count == dailyCheckIns.count else {
            throw HibiError("The backup contains duplicate records.")
        }
        let byID = Dictionary(uniqueKeysWithValues: habits.map { ($0.id, $0) })
        let byHabit = Dictionary(grouping: revisions, by: \.habitID)
        for habit in habits {
            guard days.date(habit.createdDay) != nil, habit.sortOrder >= 0,
                  habit.name == habit.name.trimmingCharacters(in: .whitespacesAndNewlines),
                  HabitOptions.issue(habit, mask: 127) == nil,
                  let history = byHabit[habit.id]?.sorted(by: { $0.effectiveDay < $1.effectiveDay }),
                  history.first?.effectiveDay == habit.createdDay,
                  history.last?.active == !habit.archived,
                  Set(history.map(\.effectiveDay)).count == history.count else {
                throw HibiError("A habit or its schedule history is invalid.")
            }
        }
        for revision in revisions {
            guard byID[revision.habitID] != nil, days.date(revision.effectiveDay) != nil,
                  (1...127).contains(revision.weekdaysMask) else { throw HibiError("A schedule revision is invalid.") }
        }
        var future = 0
        for record in completions {
            guard let habit = byID[record.habitID], days.date(record.dayKey) != nil, record.dayKey >= habit.createdDay else {
                throw HibiError("A completion has an invalid date or missing habit.")
            }
            if record.dayKey > today { future += 1 }
        }
        for event in events {
            guard days.date(event.dayKey) != nil,
                  event.title == event.title.trimmingCharacters(in: .whitespacesAndNewlines),
                  EventOptions.issue(event) == nil else {
                throw HibiError("A calendar event in the backup is invalid.")
            }
        }
        for note in notes {
            guard days.date(note.dayKey) != nil else {
                throw HibiError("A journal note in the backup has an invalid date.")
            }
        }
        for checkIn in dailyCheckIns {
            guard days.date(checkIn.dayKey) != nil else {
                throw HibiError("A daily check-in in the backup has an invalid date.")
            }
        }
        for session in focusSessions {
            guard days.date(session.dayKey) != nil, session.minutes > 0 else {
                throw HibiError("A focus session in the backup is invalid.")
            }
        }
        return (backup, future)
    }

    static func csv(_ backup: Backup) -> Data {
        let names = Dictionary(uniqueKeysWithValues: backup.habits.map { ($0.id, $0.name) })
        let rows = backup.completions.sorted { ($0.dayKey, $0.uniqueKey) < ($1.dayKey, $1.uniqueKey) }.map {
            let name = names[$0.habitID, default: ""]
            let significant = name.trimmingCharacters(in: .whitespaces)
            let dangerous = significant.first.map { "=+-@".contains($0) } == true ||
                name.unicodeScalars.first.map { CharacterSet.controlCharacters.contains($0) } == true
            let safe = (dangerous ? "'" : "") + name
            return [$0.habitID.uuidString.lowercased(), safe, $0.dayKey, $0.completedAt.formatted(.iso8601)].map {
                "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            }.joined(separator: ",")
        }
        return Data((["habit_id,habit_name,day_key,completed_at"] + rows).joined(separator: "\r\n").appending("\r\n").utf8)
    }
}
