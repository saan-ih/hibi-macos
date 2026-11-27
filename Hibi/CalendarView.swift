import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct CalendarView: View {
    let state: AppState
    let repo: Repository
    @State private var displayedMonth: Date
    @State private var selectedDay: String
    @State private var deletingEvent: EventRecord?

    init(state: AppState, repo: Repository) {
        self.state = state
        self.repo = repo
        let todayDate = repo.days.date(repo.today) ?? Date()
        let comps = repo.days.calendar.dateComponents([.year, .month], from: todayDate)
        let monthStart = repo.days.calendar.date(from: comps) ?? todayDate
        _displayedMonth = State(initialValue: monthStart)
        _selectedDay = State(initialValue: repo.today)
    }

    var body: some View {
        Page {
            header
            monthGrid
            dayAgenda
        }
        .navigationTitle("Calendar")
        .confirmationDialog(
            "Delete Event?",
            isPresented: Binding(
                get: { deletingEvent != nil },
                set: { if !$0 { deletingEvent = nil } }
            ),
            titleVisibility: .visible,
            presenting: deletingEvent
        ) { event in
            Button("Delete Event", role: .destructive) {
                state.perform { try repo.deleteEvent(event.id) }
            }
        } message: { event in
            Text("“\(event.title)” will be permanently removed from your calendar.")
        }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center) {
                calendarTitle
                Spacer(minLength: 12)
                calendarNavButtons
            }
            VStack(alignment: .leading, spacing: 12) {
                calendarTitle
                calendarNavButtons
            }
        }
    }

    private var calendarTitle: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Schedule & events")
                .font(.subheadline)
                .foregroundStyle(Palette.secondary)
            Text(monthTitle)
                .font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("calendar.month")
        }
    }

    private var calendarNavButtons: some View {
        HStack(spacing: 8) {
            Button { shiftMonth(by: -1) } label: {
                Image(systemName: "chevron.left")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Previous month")

            Button("Today") {
                jumpToToday()
            }
            .buttonStyle(.bordered)
            .accessibilityIdentifier("calendar.today")

            Button { shiftMonth(by: 1) } label: {
                Image(systemName: "chevron.right")
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Next month")

            Button {
                state.eventEditor = repo.draftEvent(day: selectedDay)
            } label: {
                Label("New Event", systemImage: "plus")
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("calendar.add")
        }
    }

    private var monthGrid: some View {
        let daysInGrid = gridDays
        let eventsByDay = Dictionary(grouping: repo.events, by: \.dayKey)
        let activeIDs = repo.active.map(\.id)
        return VStack(spacing: 8) {
            // Weekday headers (Mon - Sun)
            HStack(spacing: 6) {
                ForEach(HabitOptions.weekdays, id: \.self) { weekday in
                    Text(weekday.prefix(3))
                        .font(.caption.weight(.medium))
                        .foregroundStyle(Palette.secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 7), spacing: 6) {
                ForEach(Array(daysInGrid.enumerated()), id: \.offset) { _, dayKey in
                    if let dayKey {
                        dayCell(dayKey, dayEvents: eventsByDay[dayKey] ?? [], activeIDs: activeIDs)
                    } else {
                        Color.clear.frame(height: 68)
                    }
                }
            }
        }
        .padding(16)
        .hibiGlass(cornerRadius: 18)
    }

    private func dayCell(_ dayKey: String, dayEvents: [EventRecord], activeIDs: [UUID]) -> some View {
        let isToday = dayKey == repo.today
        let isSelected = dayKey == selectedDay
        let dayNumber = Int(dayKey.suffix(2)) ?? 0
        let allHabitsDone = !activeIDs.isEmpty && repo.analytics.progress(activeIDs, dayKey).rate == 1

        return Button {
            selectedDay = dayKey
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("\(dayNumber)")
                        .font(.callout.monospacedDigit().weight(isToday ? .semibold : .regular))
                        .foregroundStyle(isToday ? Palette.canvas : Palette.ink)
                        .padding(.horizontal, isToday ? 6 : 0)
                        .padding(.vertical, isToday ? 2 : 0)
                        .background(isToday ? Palette.accentText : .clear, in: Capsule())
                    Spacer()
                    if allHabitsDone {
                        Circle()
                            .fill(Palette.accent)
                            .frame(width: 6, height: 6)
                            .help("All scheduled habits completed")
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    ForEach(dayEvents.prefix(2)) { event in
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Palette.habit(event.colorToken))
                                .frame(width: 6, height: 6)
                            Text(event.title)
                                .font(.caption2)
                                .foregroundStyle(Palette.ink)
                                .lineLimit(1)
                        }
                    }
                    if dayEvents.count > 2 {
                        Text("+\(dayEvents.count - 2) more")
                            .font(.caption2)
                            .foregroundStyle(Palette.secondary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 68, alignment: .topLeading)
            .background(isSelected ? Palette.canvas : .clear, in: RoundedRectangle(cornerRadius: 10))
            .overlay {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(isSelected ? Palette.accentText : Palette.border.opacity(0.6), lineWidth: isSelected ? 1.5 : 1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(repo.days.label(dayKey)), \(dayEvents.count) \(dayEvents.count == 1 ? "event" : "events")")
    }

    private var dayAgenda: some View {
        let dayEvents = repo.events(on: selectedDay)
        return VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    agendaTitle(dayEvents)
                    Spacer(minLength: 12)
                    agendaActions
                }
                VStack(alignment: .leading, spacing: 10) {
                    agendaTitle(dayEvents)
                    agendaActions
                }
            }

            if dayEvents.isEmpty {
                Text("Nothing planned for this day. Add an event to keep track of appointments, blocks, or reminders.")
                    .font(.callout)
                    .foregroundStyle(Palette.secondary)
                    .padding(.vertical, 8)
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(dayEvents.enumerated()), id: \.element.id) { index, event in
                        eventRow(event)
                        if index != dayEvents.count - 1 {
                            Divider().overlay(Palette.border)
                        }
                    }
                }
                .hibiGlass(cornerRadius: 16)
            }
        }
    }

    private func agendaTitle(_ dayEvents: [EventRecord]) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(repo.days.label(selectedDay))
                .font(.title2.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text("\(dayEvents.count) \(dayEvents.count == 1 ? "event" : "events")")
                .font(.callout)
                .foregroundStyle(Palette.secondary)
        }
    }

    private var agendaActions: some View {
        HStack(spacing: 8) {
            Button("Block Focus") {
                var block = repo.draftEvent(day: selectedDay)
                block.title = "Focus Block"
                block.colorToken = "matcha"
                state.eventEditor = block
            }
            .buttonStyle(.bordered)

            Button("Export .ics") {
                exportICS()
            }
            .buttonStyle(.bordered)
            .disabled(repo.events.isEmpty)

            Button("Add Event") {
                state.eventEditor = repo.draftEvent(day: selectedDay)
            }
            .buttonStyle(.bordered)
        }
    }

    private func eventRow(_ event: EventRecord) -> some View {
        HStack(alignment: .top, spacing: 12) {
            RoundedRectangle(cornerRadius: 3)
                .fill(Palette.habit(event.colorToken))
                .frame(width: 4)
                .padding(.vertical, 2)

            VStack(alignment: .leading, spacing: 4) {
                Text(event.title)
                    .font(.body.weight(.medium))
                    .foregroundStyle(Palette.ink)
                Text(event.isAllDay ? "All day" : "\(EventOptions.timeLabel(minutes: event.startMinutes)) – \(EventOptions.timeLabel(minutes: event.endMinutes))")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.secondary)
                if !event.notes.isEmpty {
                    Text(event.notes)
                        .font(.callout)
                        .foregroundStyle(Palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Spacer()

            HStack(spacing: 4) {
                Button {
                    state.eventEditor = event
                } label: {
                    Image(systemName: "pencil")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Edit \(event.title)")

                Button(role: .destructive) {
                    deletingEvent = event
                } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Delete \(event.title)")
            }
        }
        .padding(14)
    }

    private var monthTitle: String {
        displayedMonth.formatted(.dateTime.month(.wide).year())
    }

    private var gridDays: [String?] {
        let cal = repo.days.calendar
        guard let range = cal.range(of: .day, in: .month, for: displayedMonth),
              let firstOfMonth = cal.date(from: cal.dateComponents([.year, .month], from: displayedMonth)) else {
            return []
        }
        let firstKey = repo.days.key(firstOfMonth)
        let leadingEmpty = repo.days.weekday(firstKey)
        var cells: [String?] = Array(repeating: nil, count: leadingEmpty)
        for dayOffset in 0..<range.count {
            if let key = repo.days.offset(firstKey, by: dayOffset) {
                cells.append(key)
            }
        }
        while !cells.count.isMultiple(of: 7) {
            cells.append(nil)
        }
        return cells
    }

    private func shiftMonth(by delta: Int) {
        if let next = repo.days.calendar.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = next
        }
    }

    private func jumpToToday() {
        let todayDate = repo.days.date(repo.today) ?? Date()
        let comps = repo.days.calendar.dateComponents([.year, .month], from: todayDate)
        displayedMonth = repo.days.calendar.date(from: comps) ?? todayDate
        selectedDay = repo.today
    }

    private func exportICS() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "ics") ?? .plainText]
        panel.nameFieldStringValue = "Hibi-Calendar.ics"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        state.perform {
            try EventOptions.ics(repo.events).write(to: url, options: .atomic)
        }
    }
}
