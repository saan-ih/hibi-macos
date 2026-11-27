import SwiftUI

struct EventEditor: View {
    let state: AppState
    let repo: Repository
    let original: EventRecord
    let existing: Bool
    @State private var draft: EventRecord
    @State private var discard = false
    @State private var notice: Notice?
    @FocusState private var titleFocused: Bool

    init(state: AppState, repo: Repository, event: EventRecord) {
        self.state = state
        self.repo = repo
        self.original = event
        self.existing = repo.events.contains { $0.id == event.id }
        self._draft = State(initialValue: event)
    }

    private var dirty: Bool { draft != original }
    private var issue: String? { EventOptions.issue(draft) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(existing ? "Edit Event" : "New Event")
                .font(.title.weight(.semibold))
                .padding(20)
                .accessibilityAddTraits(.isHeader)

            Form {
                SwiftUI.Section("Event") {
                    TextField("Title", text: $draft.title)
                        .focused($titleFocused)
                        .accessibilityIdentifier("event.title")

                    DatePicker("Date", selection: dateBinding, displayedComponents: .date)
                        .accessibilityIdentifier("event.date")

                    Toggle("All-day", isOn: $draft.isAllDay)

                    if !draft.isAllDay {
                        DatePicker("Starts", selection: timeBinding(minutes: $draft.startMinutes), displayedComponents: .hourAndMinute)
                        DatePicker("Ends", selection: timeBinding(minutes: $draft.endMinutes), displayedComponents: .hourAndMinute)
                    }

                    Picker("Color", selection: $draft.colorToken) {
                        ForEach(HabitOptions.colors, id: \.self) { token in
                            Label {
                                Text(token.capitalized)
                            } icon: {
                                Image(systemName: "circle.fill")
                                    .foregroundStyle(Palette.habit(token))
                            }
                            .tag(token)
                        }
                    }

                    TextField("Notes", text: $draft.notes, axis: .vertical)
                        .lineLimit(2...5)
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                if let issue, dirty {
                    Text(issue)
                        .foregroundStyle(Palette.danger)
                        .font(.callout)
                }
                Spacer()
                Button("Cancel") {
                    if dirty { discard = true }
                    else { state.eventEditor = nil }
                }
                .keyboardShortcut(.cancelAction)

                Button("Save", action: save)
                    .keyboardShortcut(.defaultAction)
                    .disabled(issue != nil)
                    .accessibilityIdentifier("event.save")
            }
            .padding(16)
        }
        .frame(width: 480, height: 460)
        .interactiveDismissDisabled(dirty)
        .onAppear { titleFocused = true }
        .confirmationDialog("Discard your changes?", isPresented: $discard, titleVisibility: .visible) {
            Button("Discard Changes", role: .destructive) {
                state.eventEditor = nil
            }
        }
        .notice($notice)
    }

    private var dateBinding: Binding<Date> {
        Binding(
            get: { repo.days.date(draft.dayKey) ?? Date() },
            set: { draft.dayKey = repo.days.key($0) }
        )
    }

    private func timeBinding(minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: {
                var comps = Calendar.current.dateComponents([.year, .month, .day], from: Date())
                comps.hour = minutes.wrappedValue / 60
                comps.minute = minutes.wrappedValue % 60
                return Calendar.current.date(from: comps) ?? Date()
            },
            set: {
                let comps = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes.wrappedValue = (comps.hour ?? 0) * 60 + (comps.minute ?? 0)
            }
        )
    }

    private func save() {
        do {
            try repo.saveEvent(draft)
            state.eventEditor = nil
        } catch {
            notice = Notice(title: "Couldn’t save event", message: error.localizedDescription)
        }
    }
}
