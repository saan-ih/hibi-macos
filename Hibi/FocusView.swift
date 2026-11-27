import SwiftUI

struct FocusView: View {
    let state: AppState
    let repo: Repository
    @Bindable var timer: PomodoroTimer
    @Bindable var ambient: AmbientSoundPlayer
    @State private var showSettings = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Page {
            header
            phasePicker
            timerRing
            controls
            habitLinkCard
            if showSettings {
                durationSettings
            }
        }
        .navigationTitle("Focus")
        .onChange(of: repo.active.map(\.id)) {
            if let linked = timer.linkedHabitID, !repo.active.contains(where: { $0.id == linked }) {
                timer.linkedHabitID = nil
            }
        }
    }

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 6) {
                Text(timer.phase.subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Palette.secondary)
                Text("Focus")
                    .font(.largeTitle.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("\(timer.completedFocusSessionsToday) \(timer.completedFocusSessionsToday == 1 ? "session" : "sessions") today")
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(Palette.ink)
                Text("\(timer.completedFocusMinutesToday) min focused")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Palette.secondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var phasePicker: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                modePicker
                if !timer.isFlowMode { phaseSegmentedPicker }
                Spacer(minLength: 8)
                durationsButton
            }
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    modePicker
                    Spacer()
                    durationsButton
                }
                if !timer.isFlowMode { phaseSegmentedPicker }
            }
        }
    }

    private var modePicker: some View {
        Picker("Mode", selection: Binding(
            get: { timer.isFlowMode },
            set: { timer.setFlowMode($0) }
        )) {
            Text("Pomodoro").tag(false)
            Text("Flow").tag(true)
        }
        .pickerStyle(.segmented)
        .fixedSize()
    }

    private var phaseSegmentedPicker: some View {
        Picker("Phase", selection: Binding(
            get: { timer.phase },
            set: { timer.selectPhase($0) }
        )) {
            ForEach(PomodoroPhase.allCases) { phase in
                Text(phase.title).tag(phase)
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .accessibilityIdentifier("focus.phase")
    }

    private var durationsButton: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
                showSettings.toggle()
            }
        } label: {
            Label("Durations", systemImage: "slider.horizontal.3")
                .font(.callout)
        }
        .buttonStyle(.bordered)
        .accessibilityIdentifier("focus.durations")
    }

    private var timerRing: some View {
        VStack(spacing: 20) {
            ZStack {
                Circle()
                    .stroke(Palette.border, lineWidth: 10)

                Circle()
                    .trim(from: 0, to: timer.progress)
                    .stroke(
                        timer.phase.tint,
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: timer.progress)

                VStack(spacing: 8) {
                    Text(timer.isFlowMode ? "FLOWMODORO" : timer.phase.title.uppercased())
                        .font(.caption.weight(.medium))
                        .tracking(1.6)
                        .foregroundStyle(Palette.secondary)

                    Text(timer.formattedRemaining)
                        .font(.system(size: 56, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Palette.ink)
                        .accessibilityIdentifier("focus.time")

                    if timer.isFlowMode && timer.flowElapsedSeconds >= 60 {
                        Text("Suggested break: \(timer.suggestedFlowBreakMinutes)m")
                            .font(.caption)
                            .foregroundStyle(Palette.secondary)
                    } else if let linked = linkedHabit {
                        Label(linked.name, systemImage: linked.symbol)
                            .font(.callout)
                            .foregroundStyle(Palette.habit(linked.colorToken))
                            .lineLimit(1)
                            .frame(maxWidth: 190)
                    }
                }
            }
            .frame(width: 264, height: 264)
            .padding(.vertical, 8)

            // 4-session cycle indicator
            HStack(spacing: 10) {
                ForEach(0..<4, id: \.self) { index in
                    Circle()
                        .fill(index < timer.cycleCount ? Palette.accentText : Palette.border)
                        .frame(width: 8, height: 8)
                }
            }
            .accessibilityLabel("Cycle progress: \(timer.cycleCount) of 4 focus sessions")
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
        .hibiGlass(cornerRadius: 18)
    }

    private var controls: some View {
        HStack(spacing: 12) {
            Button {
                timer.reset()
            } label: {
                Label("Reset", systemImage: "arrow.counterclockwise")
                    .frame(minWidth: 88)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .accessibilityIdentifier("focus.reset")

            Button {
                timer.toggle()
            } label: {
                Label(timer.isRunning ? "Pause" : "Start", systemImage: timer.isRunning ? "pause.fill" : "play.fill")
                    .frame(minWidth: 132)
            }
            .buttonStyle(.borderedProminent)
            .tint(timer.phase.tint)
            .controlSize(.large)
            .accessibilityIdentifier("focus.toggle")

            if timer.isFlowMode {
                Button {
                    timer.finishFlowSession()
                } label: {
                    Label("Finish", systemImage: "checkmark")
                        .frame(minWidth: 88)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .disabled(timer.flowElapsedSeconds < 60)
            } else {
                Button {
                    timer.skip()
                } label: {
                    Label("Skip", systemImage: "forward.end")
                        .frame(minWidth: 88)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("focus.skip")
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder
    private var habitLinkCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Dynamic Island")
                    .font(.headline)
                Spacer()
                Toggle("Show live timer on notch", isOn: Bindable(state).islandEnabled)
                    .toggleStyle(.switch)
            }

            Divider().overlay(Palette.border)

            ViewThatFits(in: .horizontal) {
                HStack {
                    Text("Ambient Sound")
                        .font(.headline)
                    Spacer()
                    ambientControls
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Ambient Sound")
                        .font(.headline)
                    ambientControls
                }
            }

            Divider().overlay(Palette.border)

            HStack {
                Text("Habit Pair")
                    .font(.headline)
                Spacer()
                Picker("Habit", selection: $timer.linkedHabitID) {
                    Text("None").tag(nil as UUID?)
                    ForEach(repo.active) { habit in
                        Label(habit.name, systemImage: habit.symbol).tag(Optional(habit.id))
                    }
                }
                .labelsHidden()
                .frame(maxWidth: 260)
            }

            if timer.justCompletedPhase == .focus {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.seal")
                        .foregroundStyle(Palette.accentText)
                    Text("Focus session complete.")
                        .font(.callout)
                        .foregroundStyle(Palette.ink)
                    Spacer()
                    if let linked = linkedHabit, !repo.analytics.isComplete(linked.id, repo.today) {
                        Button("Mark “\(linked.name)” Complete") {
                            state.perform {
                                try repo.toggle(linked.id, day: repo.today)
                                timer.justCompletedPhase = nil
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(12)
                .background(Palette.canvas, in: RoundedRectangle(cornerRadius: 10))
                .overlay {
                    RoundedRectangle(cornerRadius: 10).strokeBorder(Palette.border)
                }
            }
        }
        .padding(16)
        .hibiGlass(cornerRadius: 16)
    }

    private var durationSettings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Session Durations")
                .font(.headline)

            HStack(spacing: 8) {
                ForEach([15, 25, 45, 60], id: \.self) { mins in
                    Button("\(mins)m") {
                        timer.updateDurations(
                            focus: mins,
                            shortBreak: timer.settings.shortBreakMinutes,
                            longBreak: timer.settings.longBreakMinutes
                        )
                    }
                    .buttonStyle(.bordered)
                    .tint(timer.settings.focusMinutes == mins ? Palette.accentText : Palette.secondary)
                }
                Spacer()
                Toggle("Completion chime", isOn: $timer.playSoundOnFinish)
                    .toggleStyle(.switch)
            }

            Divider().overlay(Palette.border)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 155), spacing: 12)], alignment: .leading, spacing: 12) {
                Stepper("Focus: \(timer.settings.focusMinutes)m", value: Binding(
                    get: { timer.settings.focusMinutes },
                    set: { timer.updateDurations(focus: $0, shortBreak: timer.settings.shortBreakMinutes, longBreak: timer.settings.longBreakMinutes) }
                ), in: 1...120)

                Stepper("Short: \(timer.settings.shortBreakMinutes)m", value: Binding(
                    get: { timer.settings.shortBreakMinutes },
                    set: { timer.updateDurations(focus: timer.settings.focusMinutes, shortBreak: $0, longBreak: timer.settings.longBreakMinutes) }
                ), in: 1...60)

                Stepper("Long: \(timer.settings.longBreakMinutes)m", value: Binding(
                    get: { timer.settings.longBreakMinutes },
                    set: { timer.updateDurations(focus: timer.settings.focusMinutes, shortBreak: timer.settings.shortBreakMinutes, longBreak: $0) }
                ), in: 1...90)
            }
            .font(.callout.monospacedDigit())
        }
        .padding(16)
        .hibiGlass(cornerRadius: 16)
    }

    private var ambientControls: some View {
        HStack(spacing: 10) {
            Picker("Ambient", selection: $ambient.selected) {
                ForEach(AmbientSoundscape.allCases) { kind in
                    Text(kind.rawValue).tag(kind)
                }
            }
            .pickerStyle(.segmented)
            .fixedSize()
            if ambient.selected != .off {
                Slider(value: $ambient.volume, in: 0.05...0.8)
                    .frame(width: 90)
            }
        }
    }

    private var linkedHabit: HabitRecord? {
        guard let id = timer.linkedHabitID else { return nil }
        return repo.active.first { $0.id == id }
    }
}
