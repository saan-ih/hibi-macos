import Foundation
import SwiftData

enum ThemeChoice: String, Codable, CaseIterable {
    case system, light, dark
}

struct Preferences: Codable, Equatable {
    var theme: ThemeChoice = .system
    var menuBarVisible = true
    var backupVersion = 1
    var eveningWindDownEnabled = false
    var eveningWindDownHour = 21
    var eveningWindDownMinute = 0

    enum CodingKeys: String, CodingKey {
        case theme, menuBarVisible, backupVersion, eveningWindDownEnabled, eveningWindDownHour, eveningWindDownMinute
    }

    init(
        theme: ThemeChoice = .system,
        menuBarVisible: Bool = true,
        backupVersion: Int = 1,
        eveningWindDownEnabled: Bool = false,
        eveningWindDownHour: Int = 21,
        eveningWindDownMinute: Int = 0
    ) {
        self.theme = theme
        self.menuBarVisible = menuBarVisible
        self.backupVersion = backupVersion
        self.eveningWindDownEnabled = eveningWindDownEnabled
        self.eveningWindDownHour = eveningWindDownHour
        self.eveningWindDownMinute = eveningWindDownMinute
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        theme = try c.decodeIfPresent(ThemeChoice.self, forKey: .theme) ?? .system
        menuBarVisible = try c.decodeIfPresent(Bool.self, forKey: .menuBarVisible) ?? true
        backupVersion = try c.decodeIfPresent(Int.self, forKey: .backupVersion) ?? 1
        eveningWindDownEnabled = try c.decodeIfPresent(Bool.self, forKey: .eveningWindDownEnabled) ?? false
        eveningWindDownHour = try c.decodeIfPresent(Int.self, forKey: .eveningWindDownHour) ?? 21
        eveningWindDownMinute = try c.decodeIfPresent(Int.self, forKey: .eveningWindDownMinute) ?? 0
    }
}

enum TimeOfDay: String, Codable, CaseIterable, Identifiable {
    case anytime, morning, afternoon, evening
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .anytime: "clock"
        case .morning: "sunrise"
        case .afternoon: "sun.max"
        case .evening: "moon.stars"
        }
    }
}

struct HabitRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = ""
    var notes = ""
    var symbol = "leaf"
    var colorToken = "matcha"
    var createdAt: Date
    var createdDay: String
    var sortOrder = 0
    var archived = false
    var reminderEnabled = false
    var reminderHour: Int? = 9
    var reminderMinute: Int? = 0
    var timeOfDay: TimeOfDay = .anytime

    enum CodingKeys: String, CodingKey {
        case id, name, notes, symbol, colorToken, createdAt, createdDay, sortOrder, archived, reminderEnabled, reminderHour, reminderMinute, timeOfDay
    }

    init(
        id: UUID = UUID(),
        name: String = "",
        notes: String = "",
        symbol: String = "leaf",
        colorToken: String = "matcha",
        createdAt: Date,
        createdDay: String,
        sortOrder: Int = 0,
        archived: Bool = false,
        reminderEnabled: Bool = false,
        reminderHour: Int? = 9,
        reminderMinute: Int? = 0,
        timeOfDay: TimeOfDay = .anytime
    ) {
        self.id = id
        self.name = name
        self.notes = notes
        self.symbol = symbol
        self.colorToken = colorToken
        self.createdAt = createdAt
        self.createdDay = createdDay
        self.sortOrder = sortOrder
        self.archived = archived
        self.reminderEnabled = reminderEnabled
        self.reminderHour = reminderHour
        self.reminderMinute = reminderMinute
        self.timeOfDay = timeOfDay
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        notes = try c.decode(String.self, forKey: .notes)
        symbol = try c.decode(String.self, forKey: .symbol)
        colorToken = try c.decode(String.self, forKey: .colorToken)
        createdAt = try c.decode(Date.self, forKey: .createdAt)
        createdDay = try c.decode(String.self, forKey: .createdDay)
        sortOrder = try c.decode(Int.self, forKey: .sortOrder)
        archived = try c.decode(Bool.self, forKey: .archived)
        reminderEnabled = try c.decode(Bool.self, forKey: .reminderEnabled)
        reminderHour = try c.decodeIfPresent(Int.self, forKey: .reminderHour)
        reminderMinute = try c.decodeIfPresent(Int.self, forKey: .reminderMinute)
        timeOfDay = try c.decodeIfPresent(TimeOfDay.self, forKey: .timeOfDay) ?? .anytime
    }
}

struct RevisionRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    let habitID: UUID
    let effectiveDay: String
    var weekdaysMask: Int
    var active: Bool
}

struct CompletionRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    let habitID: UUID
    let dayKey: String
    let completedAt: Date
    var uniqueKey: String { "\(habitID.uuidString.lowercased()):\(dayKey)" }
}

@Model final class StoredHabit {
    @Attribute(.unique) var id: UUID
    var record: HabitRecord

    init(_ record: HabitRecord) {
        id = record.id
        self.record = record
    }
}

@Model final class StoredRevision {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var key: String
    var record: RevisionRecord

    init(_ record: RevisionRecord) {
        id = record.id
        key = "\(record.habitID.uuidString.lowercased()):\(record.effectiveDay)"
        self.record = record
    }
}

@Model final class StoredCompletion {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var key: String
    var record: CompletionRecord

    init(_ record: CompletionRecord) {
        id = record.id
        key = record.uniqueKey
        self.record = record
    }
}

enum HabitOptions {
    static let symbols = ["leaf", "book", "cup.and.saucer", "figure.walk", "drop", "moon", "pencil", "music.note", "heart", "sun.max", "sparkles", "bicycle"]
    static let colors = ["matcha", "ink", "clay", "ochre", "indigo", "rose"]
    static let weekdays = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]

    static func issue(_ habit: HabitRecord, mask: Int) -> String? {
        let name = habit.name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !(1...60).contains(name.count) { return "Enter a name between 1 and 60 characters." }
        if habit.notes.count > 500 { return "Keep notes to 500 characters or fewer." }
        if !(1...127).contains(mask) { return "Choose at least one weekday." }
        if !symbols.contains(habit.symbol) || !colors.contains(habit.colorToken) { return "Choose an available icon and color." }
        if let hour = habit.reminderHour, !(0...23).contains(hour) { return "Choose a valid reminder hour." }
        if let minute = habit.reminderMinute, !(0...59).contains(minute) { return "Choose a valid reminder minute." }
        if habit.reminderEnabled && (habit.reminderHour == nil || habit.reminderMinute == nil) { return "Choose a reminder time." }
        return nil
    }
}

struct EventRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var notes = ""
    var dayKey: String
    var isAllDay = false
    var startMinutes = 540
    var endMinutes = 600
    var colorToken = "matcha"
    var createdAt: Date
}

@Model final class StoredEvent {
    @Attribute(.unique) var id: UUID
    var record: EventRecord

    init(_ record: EventRecord) {
        id = record.id
        self.record = record
    }
}

enum EventOptions {
    static func issue(_ event: EventRecord) -> String? {
        let title = event.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if !(1...100).contains(title.count) { return "Enter a title between 1 and 100 characters." }
        if event.notes.count > 500 { return "Keep notes to 500 characters or fewer." }
        if !HabitOptions.colors.contains(event.colorToken) { return "Choose an available color." }
        if !event.isAllDay {
            guard (0..<1440).contains(event.startMinutes), (1...1440).contains(event.endMinutes),
                  event.endMinutes > event.startMinutes else {
                return "End time must be after start time."
            }
        }
        return nil
    }

    static func timeLabel(minutes: Int) -> String {
        let clamped = max(0, min(1440, minutes))
        let hour = (clamped / 60) % 24
        let minute = clamped % 60
        var comps = DateComponents()
        comps.hour = hour
        comps.minute = minute
        let date = Calendar.current.date(from: comps) ?? Date()
        return date.formatted(date: .omitted, time: .shortened)
    }

    static func icsEscape(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: ";", with: "\\;")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: "\r\n", with: "\\n")
            .replacingOccurrences(of: "\n", with: "\\n")
    }

    static func ics(_ events: [EventRecord]) -> Data {
        var lines = ["BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//Hibi//Calendar//EN"]
        for event in events {
            let compactDay = event.dayKey.replacingOccurrences(of: "-", with: "")
            lines.append("BEGIN:VEVENT")
            lines.append("UID:\(event.id.uuidString)")
            lines.append("SUMMARY:\(icsEscape(event.title))")
            if event.isAllDay {
                lines.append("DTSTART;VALUE=DATE:\(compactDay)")
            } else {
                let sh = String(format: "%02d%02d00", event.startMinutes / 60, event.startMinutes % 60)
                let eh = String(format: "%02d%02d00", event.endMinutes / 60, event.endMinutes % 60)
                lines.append("DTSTART:\(compactDay)T\(sh)")
                lines.append("DTEND:\(compactDay)T\(eh)")
            }
            if !event.notes.isEmpty { lines.append("DESCRIPTION:\(icsEscape(event.notes))") }
            lines.append("END:VEVENT")
        }
        lines.append("END:VCALENDAR")
        return Data(lines.joined(separator: "\r\n").utf8)
    }
}

struct NoteRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var title = ""
    var rtfData = Data()
    var plainText = ""
    var tags: [String] = []
    var isPinned = false
    var dayKey: String
    var createdAt: Date
    var updatedAt: Date
}

@Model final class StoredNote {
    @Attribute(.unique) var id: UUID
    var record: NoteRecord

    init(_ record: NoteRecord) {
        id = record.id
        self.record = record
    }
}

struct FocusSessionRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var dayKey: String
    var minutes: Int
    var mode: String
    var habitID: UUID?
    var completedAt: Date
}

@Model final class StoredFocusSession {
    @Attribute(.unique) var id: UUID
    var record: FocusSessionRecord

    init(_ record: FocusSessionRecord) {
        id = record.id
        self.record = record
    }
}

enum MoodChoice: String, Codable, CaseIterable, Identifiable {
    case calm, focused, tired
    var id: Self { self }
    var title: String { rawValue.capitalized }
    var icon: String {
        switch self {
        case .calm: "leaf"
        case .focused: "sparkles"
        case .tired: "moon"
        }
    }
}

struct DailyCheckInRecord: Codable, Identifiable, Equatable {
    var id = UUID()
    var dayKey: String
    var intention = ""
    var mood: MoodChoice?
    var isRestDay = false
}

@Model final class StoredDailyCheckIn {
    @Attribute(.unique) var id: UUID
    @Attribute(.unique) var dayKey: String
    var record: DailyCheckInRecord

    init(_ record: DailyCheckInRecord) {
        id = record.id
        dayKey = record.dayKey
        self.record = record
    }
}
