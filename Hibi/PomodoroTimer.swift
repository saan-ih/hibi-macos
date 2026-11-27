import AppKit
import Foundation
import Observation
import SwiftUI

enum PomodoroPhase: String, CaseIterable, Identifiable {
    case focus
    case shortBreak
    case longBreak

    var id: Self { self }

    var title: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Short Break"
        case .longBreak: "Long Break"
        }
    }

    var subtitle: String {
        switch self {
        case .focus: "One calm block of attention."
        case .shortBreak: "Step away and breathe."
        case .longBreak: "Rest deeply before the next cycle."
        }
    }

    var tint: Color {
        switch self {
        case .focus: Palette.accentText
        case .shortBreak: Palette.accent
        case .longBreak: Palette.habit("indigo")
        }
    }
}

struct PomodoroSettings: Codable, Equatable {
    var focusMinutes = 25
    var shortBreakMinutes = 5
    var longBreakMinutes = 15

    func minutes(for phase: PomodoroPhase) -> Int {
        switch phase {
        case .focus: focusMinutes
        case .shortBreak: shortBreakMinutes
        case .longBreak: longBreakMinutes
        }
    }
}

@MainActor @Observable
final class PomodoroTimer {
    private let clock: () -> Date
    private let defaults: UserDefaults
    private var timer: Timer?
    private var targetEndDate: Date?
    private var sessionDayKey: String
    private let days: LocalDays

    var settings: PomodoroSettings {
        didSet {
            defaults.set(settings.focusMinutes, forKey: "pomodoro.focusMinutes")
            defaults.set(settings.shortBreakMinutes, forKey: "pomodoro.shortBreakMinutes")
            defaults.set(settings.longBreakMinutes, forKey: "pomodoro.longBreakMinutes")
            if !isRunning && remainingSeconds == totalSeconds {
                let updated = settings.minutes(for: phase) * 60
                totalSeconds = updated
                remainingSeconds = updated
            }
        }
    }

    private(set) var phase: PomodoroPhase = .focus
    private(set) var isRunning = false
    private(set) var remainingSeconds: Int
    private(set) var totalSeconds: Int
    private(set) var isFlowMode = false
    private(set) var flowElapsedSeconds = 0
    private var flowStartDate: Date?
    private(set) var completedFocusSessionsToday = 0
    private(set) var completedFocusMinutesToday = 0
    private(set) var cycleCount = 0
    var linkedHabitID: UUID?
    var justCompletedPhase: PomodoroPhase?
    var playSoundOnFinish = true
    var onSessionComplete: ((Int, String, UUID?) -> Void)?

    init(
        defaults: UserDefaults = .standard,
        clock: @escaping () -> Date = Date.init,
        days: LocalDays = LocalDays()
    ) {
        self.defaults = defaults
        self.clock = clock
        self.days = days
        self.sessionDayKey = days.key(clock())

        let focus = defaults.object(forKey: "pomodoro.focusMinutes") as? Int ?? 25
        let shortBreak = defaults.object(forKey: "pomodoro.shortBreakMinutes") as? Int ?? 5
        let longBreak = defaults.object(forKey: "pomodoro.longBreakMinutes") as? Int ?? 15
        let loaded = PomodoroSettings(
            focusMinutes: max(1, min(120, focus)),
            shortBreakMinutes: max(1, min(60, shortBreak)),
            longBreakMinutes: max(1, min(90, longBreak))
        )
        self.settings = loaded
        let initialSeconds = loaded.focusMinutes * 60
        self.totalSeconds = initialSeconds
        self.remainingSeconds = initialSeconds
    }

    var progress: Double {
        if isFlowMode {
            return Double(flowElapsedSeconds % 3600) / 3600.0
        }
        guard totalSeconds > 0 else { return 0 }
        return min(1, max(0, Double(totalSeconds - remainingSeconds) / Double(totalSeconds)))
    }

    var formattedRemaining: String {
        let value = isFlowMode ? flowElapsedSeconds : remainingSeconds
        let minutes = value / 60
        let seconds = value % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var suggestedFlowBreakMinutes: Int {
        max(1, flowElapsedSeconds / 300)
    }

    func setFlowMode(_ enabled: Bool) {
        guard isFlowMode != enabled else { return }
        pause()
        justCompletedPhase = nil
        isFlowMode = enabled
        flowElapsedSeconds = 0
        flowStartDate = nil
        if !enabled {
            let seconds = settings.minutes(for: phase) * 60
            totalSeconds = seconds
            remainingSeconds = seconds
        }
    }

    func finishFlowSession() {
        guard isFlowMode else { return }
        pause()
        refreshDayIfNeeded()
        let mins = max(1, flowElapsedSeconds / 60)
        if flowElapsedSeconds >= 60 {
            completedFocusSessionsToday += 1
            completedFocusMinutesToday += mins
            onSessionComplete?(mins, "flow", linkedHabitID)
            justCompletedPhase = .focus
        }
        flowElapsedSeconds = 0
        flowStartDate = nil
    }

    func toggle() {
        isRunning ? pause() : start()
    }

    func start() {
        guard !isRunning else { return }
        refreshDayIfNeeded()
        justCompletedPhase = nil
        isRunning = true
        if isFlowMode {
            flowStartDate = clock().addingTimeInterval(TimeInterval(-flowElapsedSeconds))
        } else {
            if remainingSeconds <= 0 {
                remainingSeconds = totalSeconds
            }
            targetEndDate = clock().addingTimeInterval(TimeInterval(remainingSeconds))
        }
        scheduleTimer()
    }

    func pause() {
        guard isRunning else { return }
        syncRemaining(now: clock())
        isRunning = false
        targetEndDate = nil
        flowStartDate = nil
        timer?.invalidate()
        timer = nil
    }

    func reset() {
        pause()
        justCompletedPhase = nil
        if isFlowMode {
            flowElapsedSeconds = 0
            flowStartDate = nil
        } else {
            let seconds = settings.minutes(for: phase) * 60
            totalSeconds = seconds
            remainingSeconds = seconds
        }
    }

    func selectPhase(_ next: PomodoroPhase) {
        pause()
        justCompletedPhase = nil
        phase = next
        let seconds = settings.minutes(for: next) * 60
        totalSeconds = seconds
        remainingSeconds = seconds
    }

    func skip() {
        pause()
        justCompletedPhase = nil
        advancePhase(completed: false)
    }

    func updateDurations(focus: Int, shortBreak: Int, longBreak: Int) {
        settings = PomodoroSettings(
            focusMinutes: max(1, min(120, focus)),
            shortBreakMinutes: max(1, min(60, shortBreak)),
            longBreakMinutes: max(1, min(90, longBreak))
        )
        if !isRunning {
            let updated = settings.minutes(for: phase) * 60
            totalSeconds = updated
            remainingSeconds = updated
        }
    }

    func tick(now: Date? = nil) {
        guard isRunning else { return }
        let current = now ?? clock()
        syncRemaining(now: current)
        if !isFlowMode && remainingSeconds <= 0 {
            completeCurrentPhase()
        }
    }

    private func syncRemaining(now: Date) {
        if isFlowMode {
            guard let flowStartDate else { return }
            flowElapsedSeconds = max(0, Int(floor(now.timeIntervalSince(flowStartDate))))
            return
        }
        guard let targetEndDate else { return }
        let delta = Int(ceil(targetEndDate.timeIntervalSince(now)))
        remainingSeconds = max(0, delta)
    }

    private func completeCurrentPhase() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        targetEndDate = nil
        refreshDayIfNeeded()

        let finished = phase
        justCompletedPhase = finished
        if finished == .focus {
            completedFocusSessionsToday += 1
            completedFocusMinutesToday += settings.focusMinutes
            cycleCount = (cycleCount + 1) % 4
            onSessionComplete?(settings.focusMinutes, "pomodoro", linkedHabitID)
        }

        if playSoundOnFinish {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }

        advancePhase(completed: true)
    }

    private func advancePhase(completed: Bool) {
        let next: PomodoroPhase
        switch phase {
        case .focus:
            if completed && cycleCount == 0 {
                next = .longBreak
            } else {
                next = .shortBreak
            }
        case .shortBreak, .longBreak:
            next = .focus
        }
        phase = next
        let seconds = settings.minutes(for: next) * 60
        totalSeconds = seconds
        remainingSeconds = seconds
    }

    private func refreshDayIfNeeded() {
        let today = days.key(clock())
        if today != sessionDayKey {
            sessionDayKey = today
            completedFocusSessionsToday = 0
            completedFocusMinutesToday = 0
            cycleCount = 0
        }
    }

    private func scheduleTimer() {
        timer?.invalidate()
        let scheduled = Timer(timeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.tick()
            }
        }
        timer = scheduled
        RunLoop.main.add(scheduled, forMode: .common)
    }
}
