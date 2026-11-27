import Foundation

struct LocalDays: Sendable {
    let calendar: Calendar

    init(zone: TimeZone = .current) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        calendar.firstWeekday = 2
        self.calendar = calendar
    }

    func key(_ date: Date) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    func date(_ key: String) -> Date? {
        let bytes = Array(key.utf8)
        guard bytes.count == 10, bytes[4] == 45, bytes[7] == 45,
              let year = Int(key.prefix(4)), (1...9999).contains(year),
              let month = Int(key.dropFirst(5).prefix(2)), let day = Int(key.suffix(2)),
              let date = calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)),
              self.key(date) == key else { return nil }
        return date
    }

    func offset(_ key: String, by days: Int) -> String? {
        date(key).flatMap { calendar.date(byAdding: .day, value: days, to: $0) }.map(self.key)
    }

    func weekday(_ key: String) -> Int {
        date(key).map { (calendar.component(.weekday, from: $0) + 5) % 7 } ?? 0
    }

    func label(_ key: String) -> String {
        date(key)?.formatted(.dateTime.weekday(.wide).month(.wide).day()
            .locale(.current).withTimeZone(calendar.timeZone)) ?? key
    }
}

private extension Date.FormatStyle {
    func withTimeZone(_ zone: TimeZone) -> Self {
        var style = self
        style.timeZone = zone
        return style
    }
}

struct DayProgress: Equatable {
    var complete = 0
    var eligible = 0
    var rate: Double? { eligible == 0 ? nil : Double(complete) / Double(eligible) }
    var summary: String { "\(complete) of \(eligible) complete" }
}

struct Analytics {
    let days: LocalDays
    let revisions: [UUID: [RevisionRecord]]
    let completed: [UUID: Set<String>]

    init(days: LocalDays, revisions: [RevisionRecord], completions: [CompletionRecord]) {
        self.days = days
        self.revisions = Dictionary(grouping: revisions, by: \.habitID)
            .mapValues { $0.sorted { $0.effectiveDay < $1.effectiveDay } }
        completed = Dictionary(grouping: completions, by: \.habitID).mapValues { Set($0.map(\.dayKey)) }
    }

    func isComplete(_ id: UUID, _ day: String) -> Bool {
        completed[id]?.contains(day) == true
    }

    func revision(_ id: UUID, _ day: String) -> RevisionRecord? {
        revisions[id]?.last { $0.effectiveDay <= day }
    }

    func scheduled(_ id: UUID, _ day: String, weekday: Int) -> Bool {
        guard let revision = revision(id, day), revision.active else { return false }
        return revision.weekdaysMask & (1 << weekday) != 0
    }

    func progress(_ ids: [UUID], _ day: String) -> DayProgress {
        var result = DayProgress()
        let weekday = days.weekday(day)
        for id in ids {
            if isComplete(id, day) {
                result.complete += 1
                result.eligible += 1
            } else if scheduled(id, day, weekday: weekday) {
                result.eligible += 1
            }
        }
        return result
    }

    func streak(_ habit: HabitRecord, today: String, restDays: Set<String> = []) -> (current: Int, best: Int) {
        var day = habit.createdDay
        var current = 0
        var best = 0
        while day <= today {
            if isComplete(habit.id, day) {
                current += 1
                best = max(best, current)
            } else if day != today && !restDays.contains(day) && scheduled(habit.id, day, weekday: days.weekday(day)) {
                current = 0
            }
            guard let next = days.offset(day, by: 1), next > day else { break }
            day = next
        }
        return (current, best)
    }
}
