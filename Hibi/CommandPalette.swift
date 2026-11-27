import SwiftUI

struct CommandPalette: View {
    @Bindable var state: AppState
    let repo: Repository
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private struct ActionItem: Identifiable {
        let id: String
        let title: String
        let subtitle: String
        let icon: String
        let perform: () -> Void
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(Palette.secondary)
                TextField("Jump to section, toggle habit, start focus, create note…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searchFocused)
                    .onSubmit {
                        if let first = filteredItems.first {
                            first.perform()
                            state.commandPaletteOpen = false
                        }
                    }
                Button("Esc") {
                    state.commandPaletteOpen = false
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .keyboardShortcut(.cancelAction)
            }
            .padding(16)

            Divider().overlay(Palette.border)

            ScrollView {
                LazyVStack(spacing: 4) {
                    ForEach(filteredItems) { item in
                        Button {
                            item.perform()
                            state.commandPaletteOpen = false
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: item.icon)
                                    .foregroundStyle(Palette.accentText)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                        .font(.body)
                                        .foregroundStyle(Palette.ink)
                                    Text(item.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(Palette.secondary)
                                }
                                Spacer()
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(8)
            }
            .frame(maxHeight: 340)
        }
        .frame(width: 540)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 16))
        .overlay {
            RoundedRectangle(cornerRadius: 16).strokeBorder(Palette.border)
        }
        .shadow(color: .black.opacity(0.18), radius: 24, y: 12)
        .onAppear { searchFocused = true }
    }

    private var allItems: [ActionItem] {
        var items: [ActionItem] = [
            ActionItem(id: "nav.today", title: "Go to Today", subtitle: "Daily habits & intention", icon: "checkmark.circle") {
                state.section = .today
            },
            ActionItem(id: "nav.habits", title: "Go to Habits", subtitle: "Manage habits & schedules", icon: "list.bullet") {
                state.section = .habits
            },
            ActionItem(id: "nav.journey", title: "Go to Journey", subtitle: "Streaks, heatmap & review", icon: "chart.line.uptrend.xyaxis") {
                state.section = .journey
            },
            ActionItem(id: "nav.focus", title: "Go to Focus", subtitle: "Pomodoro & Flowmodoro timer", icon: "timer") {
                state.section = .focus
            },
            ActionItem(id: "nav.calendar", title: "Go to Calendar", subtitle: "Monthly schedule & events", icon: "calendar") {
                state.section = .calendar
            },
            ActionItem(id: "nav.journal", title: "Go to Journal", subtitle: "Notes & rich writing", icon: "book.closed") {
                state.section = .journal
            },
            ActionItem(id: "nav.teleprompter", title: "Go to Teleprompter", subtitle: "Dynamic Island script scroller", icon: "text.viewfinder") {
                state.section = .teleprompter
            },
            ActionItem(id: "act.capture", title: "Open Quick Capture", subtitle: "Floating scratchpad window", icon: "square.and.pencil") {
                state.quickCapture.show(state: state)
            },
            ActionItem(id: "act.focus", title: state.pomodoro.isRunning ? "Pause Focus Timer" : "Start Focus Timer", subtitle: "\(state.pomodoro.phase.title) · \(state.pomodoro.formattedRemaining)", icon: state.pomodoro.isRunning ? "pause.circle" : "play.circle") {
                state.pomodoro.toggle()
                state.section = .focus
            },
            ActionItem(id: "act.habit", title: "New Habit", subtitle: "Create a daily habit", icon: "plus.circle") {
                state.add()
            },
            ActionItem(id: "act.event", title: "New Calendar Event", subtitle: "Add an event on Calendar", icon: "calendar.badge.plus") {
                state.section = .calendar
                state.addEvent()
            },
            ActionItem(id: "act.note", title: "New Journal Note", subtitle: "Open a blank note", icon: "square.and.pencil") {
                let note = repo.draftNote()
                state.perform { try repo.saveNote(note) }
                state.section = .journal
            },
            ActionItem(id: "act.zen", title: state.zenMode ? "Exit Zen Mode" : "Enter Zen Mode", subtitle: "Toggle distraction-free sidebar", icon: "arrow.up.left.and.arrow.down.right") {
                state.zenMode.toggle()
            }
        ]

        for habit in repo.todayHabits {
            let done = repo.analytics.isComplete(habit.id, repo.today)
            items.append(ActionItem(
                id: "habit.\(habit.id.uuidString)",
                title: "\(done ? "Uncheck" : "Complete"): \(habit.name)",
                subtitle: "Today’s habit",
                icon: done ? "checkmark.circle.fill" : "circle"
            ) {
                state.perform { try repo.toggle(habit.id, day: repo.today) }
            })
        }

        return items
    }

    private var filteredItems: [ActionItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return allItems }
        return allItems.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q)
        }
    }
}
