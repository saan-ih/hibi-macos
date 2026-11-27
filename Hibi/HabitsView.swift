import SwiftUI

struct HabitsView: View {
    let state: AppState
    let repo: Repository
    @State private var destructive: HabitAction?

    struct HabitAction: Identifiable {
        let habit: HabitRecord
        let deleting: Bool
        var id: UUID { habit.id }
        var button: String { deleting ? "Delete Permanently" : "Archive Habit" }
        var warning: String {
            deleting ? "“\(habit.name)” and its entire history will be permanently deleted."
                : "“\(habit.name)” will stop appearing in Today. Its progress stays in Journey."
        }
    }

    var body: some View {
        Page {
            if repo.habits.isEmpty {
                ContentUnavailableView {
                    Label("No habits yet", systemImage: "leaf")
                } description: {
                    Text("Add a habit to decide which days you’d like to practice it.")
                } actions: {
                    Button("Add Habit", action: state.add).buttonStyle(.borderedProminent)
                }
            } else {
                if !repo.active.isEmpty { list("Active", habits: repo.active) }
                let archived = repo.habits.filter(\.archived)
                if !archived.isEmpty { list("Archived", habits: archived) }
            }
        }
        .navigationTitle("Habits")
        .confirmationDialog(destructive?.button ?? "", isPresented: Binding(
            get: { destructive != nil }, set: { if !$0 { destructive = nil } }
        ), titleVisibility: .visible, presenting: destructive) { action in
            Button(action.button, role: .destructive) {
                state.perform {
                    if action.deleting { try repo.delete(action.habit.id) }
                    else { try repo.archive(action.habit.id, archived: true) }
                    state.reconcile()
                }
            }
        } message: { action in Text(action.warning) }
    }

    private func list(_ title: String, habits: [HabitRecord]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.title2).accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(habits.first?.archived == true ? "habits.archived" : "habits.active")
            ForEach(Array(habits.enumerated()), id: \.element.id) { index, habit in
                HStack(spacing: 12) {
                    Button {
                        state.editor = habit
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: habit.symbol)
                                .foregroundStyle(Palette.habit(habit.colorToken)).frame(width: 24)
                            Text(habit.name).multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 4)
                        }
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens habit details")
                    Menu {
                        if habit.archived {
                            Button("Restore Habit") {
                                state.perform {
                                    try repo.archive(habit.id, archived: false)
                                    state.reconcile()
                                }
                            }
                        } else {
                            Button("Move Up") { state.perform { try repo.move(habit.id, by: -1); state.reconcile() } }
                                .disabled(index == 0)
                            Button("Move Down") { state.perform { try repo.move(habit.id, by: 1); state.reconcile() } }
                                .disabled(index == habits.count - 1)
                            Button("Archive Habit") { destructive = HabitAction(habit: habit, deleting: false) }
                        }
                        Button("Delete Permanently", role: .destructive) { destructive = HabitAction(habit: habit, deleting: true) }
                    } label: {
                        Image(systemName: "ellipsis.circle").frame(width: 32, height: 32)
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .accessibilityLabel("Actions for \(habit.name)")
                }
                if index != habits.count - 1 { Divider().overlay(Palette.border) }
            }
        }
    }
}
