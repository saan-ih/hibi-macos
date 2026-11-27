import SwiftUI

private struct HeatDay: Identifiable {
    var id: String { key }
    let key: String
    let progress: DayProgress

    var tint: Color {
        guard let rate = progress.rate else { return .clear }
        if rate == 0 { return Palette.surface }
        if rate == 1 { return Palette.accentText }
        return Palette.accent.opacity(rate > 0.5 ? 0.8 : 0.42)
    }
}

struct JourneyView: View {
    @Bindable var state: AppState
    let repo: Repository
    @State private var range = 30
    @State private var selected: String?

    var body: some View {
        Page {
            ViewThatFits(in: .horizontal) {
                HStack {
                    habitPicker
                    Spacer(minLength: 8)
                    rangePicker
                }
                VStack(alignment: .leading, spacing: 10) {
                    habitPicker
                    rangePicker
                }
            }
            let habit = repo.habits.first { $0.id == state.journeyHabit }
            let ids = habit.map { [$0.id] } ?? repo.habits.map(\.id)
            let entries = heatDays(ids)
            let completed = entries.reduce(0) { $0 + $1.progress.complete }
            let opportunities = entries.reduce(0) { $0 + $1.progress.eligible }

            VStack(alignment: .leading, spacing: 8) {
                Text(opportunities == 0 ? "—" : (Double(completed) / Double(opportunities)).formatted(.percent.precision(.fractionLength(0))))
                    .font(.system(size: 44, weight: .semibold, design: .rounded))
                    .accessibilityLabel(opportunities == 0 ? "No completion rate" : "Completion rate")
                    .accessibilityValue(opportunities == 0 ? "No scheduled opportunities" : (Double(completed) / Double(opportunities)).formatted(.percent.precision(.fractionLength(0))))
                Text("\(completed) completed · \(opportunities) \(opportunities == 1 ? "opportunity" : "opportunities")")
                    .foregroundStyle(Palette.secondary)
                    .accessibilityIdentifier("journey.opportunities")
                if let habit {
                    let streak = repo.analytics.streak(habit, today: repo.today, restDays: repo.restDays)
                    HStack(spacing: 12) {
                        Text("\(habit.archived ? "Historical" : "Current") streak \(streak.current) · Best \(streak.best)")
                            .font(.callout).foregroundStyle(Palette.accentText)
                        ForEach([7, 30, 100], id: \.self) { milestone in
                            if streak.best >= milestone {
                                Label("\(milestone)d", systemImage: "seal.fill")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(Palette.habit("ochre"))
                            }
                        }
                    }
                }
            }
            weeklyReviewCard
            if repo.habits.isEmpty {
                ContentUnavailableView {
                    Label("Your journey starts with a habit", systemImage: "calendar")
                } description: { Text("Add a habit to see opportunities and progress over time.") }
                  actions: { Button("Add Habit", action: state.add).buttonStyle(.borderedProminent) }
            } else {
                Heatmap(entries: entries, days: repo.days, selected: $selected)
                history(habit)
            }
        }
        .navigationTitle("Journey")
        .onChange(of: repo.habits.map(\.id)) {
            if let id = state.journeyHabit, !repo.habits.contains(where: { $0.id == id }) { state.journeyHabit = nil }
        }
        .onChange(of: repo.today) {
            if let selected, selected > repo.today { self.selected = nil }
        }
    }

    private func heatDays(_ ids: [UUID]) -> [HeatDay] {
        (0..<range).reversed().compactMap { offset in
            guard let day = repo.days.offset(repo.today, by: -offset) else { return nil }
            return HeatDay(key: day, progress: repo.analytics.progress(ids, day))
        }
    }

    private func history(_ habit: HabitRecord?) -> some View {
        let day = selected ?? repo.today
        let weekday = repo.days.weekday(day)
        let habits = (habit.map { [$0] } ?? repo.habits).filter { $0.createdDay <= day }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Day details").font(.title2).accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("journey.details")
                Spacer()
                DatePicker("Date", selection: Binding(
                    get: { repo.days.date(selected ?? repo.today) ?? Date() },
                    set: { selected = repo.days.key($0) }
                ), in: earliestDate...latestDate, displayedComponents: .date)
                .fixedSize()
                .accessibilityIdentifier("journey.date")
            }
            Text(repo.days.label(day)).foregroundStyle(Palette.secondary)
            if habits.isEmpty {
                Text("No habits had been created by this date.").foregroundStyle(Palette.secondary)
            }
            ForEach(habits) { record in
                let complete = repo.analytics.isComplete(record.id, day)
                let scheduled = repo.analytics.scheduled(record.id, day, weekday: weekday)
                HStack {
                    CheckRow(habit: record, completed: complete) {
                        state.perform { try repo.toggle(record.id, day: day) }
                    }
                    Text(scheduled ? "Scheduled" : complete ? "Recorded completion" : "Not scheduled")
                        .font(.caption).foregroundStyle(Palette.secondary)
                }
                Divider().overlay(Palette.border)
            }
        }
    }

    private var habitPicker: some View {
        Picker("Habit", selection: $state.journeyHabit) {
            Text("All habits").tag(nil as UUID?)
            ForEach(repo.habits) { habit in
                Text(habit.archived ? "\(habit.name) (archived)" : habit.name).tag(Optional(habit.id))
            }
        }
        .frame(maxWidth: 310)
    }

    private var rangePicker: some View {
        Picker("Range", selection: $range) {
            Text("7 days").tag(7)
            Text("30 days").tag(30)
            Text("365 days").tag(365)
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .accessibilityIdentifier("journey.range")
    }

    private var latestDate: Date { repo.days.date(repo.today) ?? Date() }
    private var earliestDate: Date {
        min(repo.habits.compactMap { repo.days.date($0.createdDay) }.min() ?? latestDate, latestDate)
    }

    private var weeklyReviewCard: some View {
        let weekDays = Set((0..<7).compactMap { repo.days.offset(repo.today, by: -$0) })
        let weekFocusMinutes = repo.focusSessions.filter { weekDays.contains($0.dayKey) }.reduce(0) { $0 + $1.minutes }
        let weekNotes = repo.notes.filter { weekDays.contains($0.dayKey) }.count
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 16)], alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("7-day focus")
                    .font(.caption)
                    .foregroundStyle(Palette.secondary)
                Text("\(weekFocusMinutes) min")
                    .font(.headline.monospacedDigit())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Journal entries")
                    .font(.caption)
                    .foregroundStyle(Palette.secondary)
                Text("\(weekNotes)")
                    .font(.headline.monospacedDigit())
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Rest days")
                    .font(.caption)
                    .foregroundStyle(Palette.secondary)
                Text("\(repo.restDays.intersection(weekDays).count)")
                    .font(.headline.monospacedDigit())
            }
        }
        .padding(14)
        .hibiGlass(cornerRadius: 14)
    }
}

private struct Heatmap: View {
    let entries: [HeatDay]
    let days: LocalDays
    @Binding var selected: String?

    var body: some View {
        let firstOffset = entries.first.map { days.weekday($0.key) } ?? 0
        let dimensions = 7
        let slots = ((entries.count + firstOffset + 6) / dimensions) * dimensions
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(HabitOptions.weekdays, id: \.self) { name in
                        Text(name.prefix(3)).font(.caption2)
                            .frame(height: 22, alignment: .leading)
                    }
                }.foregroundStyle(Palette.secondary).accessibilityHidden(true)
                ScrollView(.horizontal) {
                        LazyHGrid(rows: Array(repeating: GridItem(.fixed(22), spacing: 4), count: dimensions), spacing: 4) {
                            ForEach(0..<slots, id: \.self) { slot in
                                let index = slot - firstOffset
                                if entries.indices.contains(index) {
                                    tile(entries[index])
                                } else {
                                    Color.clear.frame(width: 22, height: 22).accessibilityHidden(true)
                                }
                            }
                    }.padding(.horizontal, 2)
                }
                .defaultScrollAnchor(.trailing, for: .initialOffset)
                .defaultScrollAnchor(.leading, for: .alignment)
            }
            HStack(spacing: 12) {
                legend("No schedule", .clear, dashed: true)
                legend("Zero", Palette.surface)
                legend("Partial", Palette.accent.opacity(0.55))
                legend("All", Palette.accentText)
            }
        }
    }

    private func tile(_ day: HeatDay) -> some View {
        Button { selected = day.key } label: {
            RoundedRectangle(cornerRadius: 4)
                .fill(day.tint)
                .overlay {
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(selected == day.key ? Palette.ink : Palette.border,
                                      style: StrokeStyle(lineWidth: selected == day.key ? 2 : 1,
                                                         dash: day.progress.eligible == 0 ? [2, 2] : []))
                }
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(days.label(day.key)) · \(day.progress.eligible == 0 ? "No schedule" : day.progress.summary)")
        .accessibilityLabel("\(days.label(day.key)), \(day.key.prefix(4))")
        .accessibilityValue(day.progress.eligible == 0 ? "No schedule" : day.progress.summary)
        .accessibilityAddTraits(selected == day.key ? .isSelected : [])
    }

    private func legend(_ label: String, _ color: Color, dashed: Bool = false) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 3).fill(color)
                .overlay {
                    RoundedRectangle(cornerRadius: 3)
                        .strokeBorder(Palette.border, style: StrokeStyle(lineWidth: 1, dash: dashed ? [2, 2] : []))
                }
                .frame(width: 12, height: 12).accessibilityHidden(true)
            Text(label).font(.caption).foregroundStyle(Palette.secondary)
        }
    }
}
