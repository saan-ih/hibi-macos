import SwiftUI

private let dailyQuotes = [
    "日々是好日 — Every day is a good day.",
    "千里の道も一歩から — A journey of a thousand miles begins with a single step.",
    "継続は力なり — Continuity is strength.",
    "一期一会 — Treasure each moment, for it will never recur in the same way.",
    "雨垂れ石を穿つ — Steady drops of water pierce the stone.",
    "七転び八起き — Fall seven times, stand up eight."
]

struct Today: View {
    let state: AppState
    let repo: Repository
    @State private var intentionDraft = ""
    @State private var initializedDay = ""

    var body: some View {
        Page {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 16) {
                    todayTitleBlock
                    Spacer(minLength: 12)
                    checkInControls
                }
                VStack(alignment: .leading, spacing: 12) {
                    todayTitleBlock
                    checkInControls
                }
            }

            intentionBar

            if repo.todayHabits.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text(repo.active.isEmpty ? "Small steps start here." : "Nothing scheduled today.")
                        .font(.title2)
                    Text(repo.active.isEmpty ? "Choose one habit you’d like to return to." : "Visit Journey to review or correct a day.")
                        .foregroundStyle(Palette.secondary)
                    Button("Add Habit", systemImage: "plus", action: state.add)
                        .accessibilityIdentifier("today.add")
                        .buttonStyle(.borderedProminent)
                }
                .padding(.top, 24)
            } else {
                TodayChecklist(repo: repo)
            }
        }
        .navigationTitle("Hibi")
        .onAppear { syncCheckIn() }
        .onChange(of: repo.today) { syncCheckIn() }
    }

    private var todayTitleBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(repo.days.label(repo.today))
                .font(.subheadline).foregroundStyle(Palette.secondary)
            Text("Today")
                .font(.largeTitle.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            Text(quoteForToday)
                .font(.caption)
                .foregroundStyle(Palette.secondary)
                .italic()
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var quoteForToday: String {
        let dayNum = abs(repo.today.hashValue)
        return dailyQuotes[dayNum % dailyQuotes.count]
    }

    private var currentCheckIn: DailyCheckInRecord {
        repo.checkIn(for: repo.today)
    }

    private var checkInControls: some View {
        let checkIn = currentCheckIn
        return HStack(spacing: 6) {
            ForEach(MoodChoice.allCases) { mood in
                let selected = checkIn.mood == mood
                Button {
                    var updated = checkIn
                    updated.mood = selected ? nil : mood
                    state.perform { try repo.saveCheckIn(updated) }
                } label: {
                    Label(mood.title, systemImage: mood.icon)
                        .font(.caption)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(selected ? Palette.accentText : Palette.secondary)
            }

            Button {
                var updated = checkIn
                updated.isRestDay.toggle()
                state.perform { try repo.saveCheckIn(updated) }
            } label: {
                Label(checkIn.isRestDay ? "Rest Day" : "Rest", systemImage: "bed.double")
                    .font(.caption)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(checkIn.isRestDay ? Palette.habit("indigo") : Palette.secondary)
            .help("Rest days preserve your habit streaks without pressure")
        }
    }

    private var intentionBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "sun.horizon")
                .foregroundStyle(Palette.accentText)
            TextField("Set a calm intention for today…", text: $intentionDraft)
                .textFieldStyle(.plain)
                .font(.callout)
                .onSubmit { saveIntention() }
                .onChange(of: intentionDraft) { saveIntention() }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .background(Palette.surface, in: RoundedRectangle(cornerRadius: 10))
        .overlay {
            RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.border)
        }
    }

    private func syncCheckIn() {
        if initializedDay != repo.today {
            initializedDay = repo.today
            intentionDraft = repo.checkIn(for: repo.today).intention
        }
    }

    private func saveIntention() {
        var updated = currentCheckIn
        guard updated.intention != intentionDraft else { return }
        updated.intention = intentionDraft
        state.perform { try repo.saveCheckIn(updated) }
    }
}

struct TodayChecklist: View {
    let repo: Repository
    var compact = false
    @State private var notice: Notice?

    var body: some View {
        let habits = repo.todayHabits
        let count = habits.count { repo.analytics.isComplete($0.id, repo.today) }
        let grouped = !compact && habits.contains { $0.timeOfDay != .anytime }

        VStack(alignment: .leading, spacing: 12) {
            Text("\(count) of \(habits.count) complete")
                .font(.callout.monospacedDigit()).foregroundStyle(Palette.secondary)
                .accessibilityIdentifier("today.progress")
            if !habits.isEmpty {
                ProgressView(value: Double(count), total: Double(habits.count))
                    .tint(Palette.accent)
                    .accessibilityLabel("Today’s completion progress")
            }
            if compact && habits.count > 4 {
                ScrollView { rows(habits) }.frame(height: 248)
            } else if grouped {
                ForEach(TimeOfDay.allCases) { slot in
                    let slice = habits.filter { $0.timeOfDay == slot }
                    if !slice.isEmpty {
                        Label(slot.title, systemImage: slot.icon)
                            .font(.caption.weight(.medium))
                            .foregroundStyle(Palette.secondary)
                            .padding(.top, 6)
                        rows(slice)
                    }
                }
            } else {
                rows(habits)
            }
            if count > 0 && count == habits.count {
                Text("Enough for today.").font(.title3.weight(.medium))
                    .foregroundStyle(Palette.accentText)
            }
        }
        .notice($notice)
    }

    private func rows(_ habits: [HabitRecord]) -> some View {
        VStack(spacing: 0) {
            ForEach(habits) { habit in
                CheckRow(habit: habit, completed: repo.analytics.isComplete(habit.id, repo.today)) {
                    do {
                        try repo.toggle(habit.id, day: repo.today)
                    } catch {
                        notice = Notice(title: "Couldn’t update habit", message: error.localizedDescription)
                    }
                }
                if habit.id != habits.last?.id { Divider().overlay(Palette.border) }
            }
        }
    }
}
