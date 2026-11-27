import SwiftUI
import UserNotifications

struct HabitEditor: View {
    let state: AppState
    let repo: Repository
    let original: HabitRecord
    let originalMask: Int
    let existing: Bool
    @State private var draft: HabitRecord
    @State private var mask: Int
    @State private var discard = false
    @State private var notice: Notice?
    @FocusState private var nameFocused: Bool

    init(state: AppState, repo: Repository, habit: HabitRecord) {
        self.state = state
        self.repo = repo
        original = habit
        existing = repo.habits.contains { $0.id == habit.id }
        originalMask = repo.analytics.revisions[habit.id]?.last?.weekdaysMask ?? 127
        _draft = State(initialValue: habit)
        _mask = State(initialValue: originalMask)
    }

    private var dirty: Bool { draft != original || mask != originalMask }
    private var issue: String? { HabitOptions.issue(draft, mask: mask) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(existing ? "Edit Habit" : "New Habit")
                .font(.title.weight(.semibold)).padding(20)
                .accessibilityAddTraits(.isHeader)
            Form {
                SwiftUI.Section("Habit") {
                    TextField("Name", text: $draft.name)
                        .focused($nameFocused)
                        .accessibilityIdentifier("habit.name")
                    Picker("Icon", selection: $draft.symbol) {
                        ForEach(HabitOptions.symbols, id: \.self) { symbol in
                            Label(symbol.replacingOccurrences(of: ".", with: " ").capitalized, systemImage: symbol).tag(symbol)
                        }
                    }
                    Picker("Color", selection: $draft.colorToken) {
                        ForEach(HabitOptions.colors, id: \.self) { token in
                            Label { Text(token.capitalized) } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(Palette.habit(token))
                            }.tag(token)
                        }
                    }
                    Picker("Time of day", selection: $draft.timeOfDay) {
                        ForEach(TimeOfDay.allCases) { slot in
                            Label(slot.title, systemImage: slot.icon).tag(slot)
                        }
                    }
                    TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(2...5)
                }
                SwiftUI.Section("Schedule") {
                    HStack(spacing: 4) {
                        ForEach(HabitOptions.weekdays.indices, id: \.self) { index in
                            let on = mask & (1 << index) != 0
                            Button {
                                mask ^= 1 << index
                            } label: {
                                Text(HabitOptions.weekdays[index].prefix(3))
                                    .frame(minWidth: 36, minHeight: 28)
                                    .background(on ? Palette.accentText : Palette.surface, in: .rect(cornerRadius: 8))
                                    .foregroundStyle(on ? Palette.canvas : Palette.ink)
                                    .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border) }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(HabitOptions.weekdays[index])
                            .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                    Toggle("Remind me", isOn: $draft.reminderEnabled)
                    if draft.reminderEnabled {
                        DatePicker("Time", selection: reminderTime, displayedComponents: .hourAndMinute)
                        Text("Reminders can still arrive after you’ve completed the habit.")
                            .foregroundStyle(Palette.secondary)
                        if state.reminderStatus == .denied {
                            Text("Notifications are turned off for Hibi.").foregroundStyle(Palette.secondary)
                            Button("Open Notification Settings") { openNotificationSettings() }
                        }
                        if state.reminderSkipped.contains(draft.id) {
                            Text("This habit exceeds the 60-reminder limit. Disable reminders on another habit to make room.")
                                .foregroundStyle(Palette.danger)
                        }
                        if let warning = state.reminderWarning { Text(warning).foregroundStyle(Palette.danger) }
                    }
                }
                if existing {
                    SwiftUI.Section("History") {
                        let streak = repo.analytics.streak(original, today: repo.today)
                        LabeledContent(original.archived ? "Historical streak" : "Current streak", value: "\(streak.current) opportunities")
                        LabeledContent("Best streak", value: "\(streak.best) opportunities")
                        Button("View in Journey") {
                            if dirty { discard = true; goToJourneyAfterDiscard = true }
                            else { showHistory() }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            Divider()
            HStack {
                if let issue, dirty { Text(issue).foregroundStyle(Palette.danger).font(.callout) }
                Spacer()
                Button("Cancel") {
                    if dirty { discard = true; goToJourneyAfterDiscard = false }
                    else { state.editor = nil }
                }.keyboardShortcut(.cancelAction)
                Button("Save", action: save).keyboardShortcut(.defaultAction)
                    .disabled(issue != nil)
                    .accessibilityIdentifier("habit.save")
            }.padding(16)
        }
        .frame(width: 540, height: 510)
        .interactiveDismissDisabled(dirty)
        .onAppear { nameFocused = true }
        .confirmationDialog("Discard your changes?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) {
                if goToJourneyAfterDiscard { showHistory() }
                else { state.editor = nil }
            }
        }
        .notice($notice)
    }

    @State private var goToJourneyAfterDiscard = false

    private var reminderTime: Binding<Date> {
        Binding {
            repo.days.calendar.date(bySettingHour: draft.reminderHour ?? 9,
                                    minute: draft.reminderMinute ?? 0, second: 0, of: Date()) ?? Date()
        } set: { value in
            draft.reminderHour = repo.days.calendar.component(.hour, from: value)
            draft.reminderMinute = repo.days.calendar.component(.minute, from: value)
        }
    }

    private func showHistory() {
        state.journeyHabit = original.id
        state.section = .journey
        state.editor = nil
    }

    private func save() {
        do {
            try repo.save(draft, mask: mask)
            state.reconcile(ask: draft.reminderEnabled && !original.reminderEnabled)
            state.editor = nil
            if !existing { state.section = repo.todayHabits.contains { $0.id == draft.id } ? .today : .habits }
        } catch {
            notice = Notice(title: "Couldn’t save habit", message: error.localizedDescription)
        }
    }
}
