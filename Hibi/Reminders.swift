import Foundation
import UserNotifications

struct ReminderSpec: Equatable {
    let id: String
    let weekday: Int?
    let hour: Int
    let minute: Int
    let title: String
    let body: String

    init(id: String, weekday: Int?, hour: Int, minute: Int, title: String = "Hibi", body: String = "Time for your daily habit.") {
        self.id = id
        self.weekday = weekday
        self.hour = hour
        self.minute = minute
        self.title = title
        self.body = body
    }
}

struct ReminderPlan {
    static let prefix = "hibi.habit."
    static let windDownID = "hibi.winddown"
    var requests: [ReminderSpec] = []
    var skipped: Set<UUID> = []

    init(habits: [HabitRecord], analytics: Analytics, today: String, windDown: (enabled: Bool, hour: Int, minute: Int) = (false, 21, 0)) {
        if windDown.enabled {
            requests.append(ReminderSpec(
                id: Self.windDownID,
                weekday: nil,
                hour: windDown.hour,
                minute: windDown.minute,
                title: "Hibi · Evening Wind-Down",
                body: "How did today go? Take 60 seconds to reflect in your Journal."
            ))
        }
        for habit in habits where habit.reminderEnabled && !habit.archived {
            guard let revision = analytics.revision(habit.id, today), revision.active,
                  let hour = habit.reminderHour, let minute = habit.reminderMinute else { continue }
            let weekdays = (0..<7).filter { revision.weekdaysMask & (1 << $0) != 0 }
            guard requests.count + weekdays.count <= 60 else {
                skipped.insert(habit.id)
                continue
            }
            requests += weekdays.map { index in
                ReminderSpec(id: "\(Self.prefix)\(habit.id.uuidString.lowercased()).\(index)",
                             weekday: (index + 1) % 7 + 1, hour: hour, minute: minute)
            }
        }
    }
}

@MainActor
protocol NotificationClient {
    func status() async -> UNAuthorizationStatus
    func request() async throws
    func pending() async -> [UNNotificationRequest]
    func remove(_ ids: [String])
    func add(_ spec: ReminderSpec) async throws
}

@MainActor
struct SystemNotifications: NotificationClient {
    let center = UNUserNotificationCenter.current()

    func status() async -> UNAuthorizationStatus { await center.notificationSettings().authorizationStatus }
    func request() async throws { _ = try await center.requestAuthorization(options: [.alert, .sound]) }
    func pending() async -> [UNNotificationRequest] { await center.pendingNotificationRequests() }
    func remove(_ ids: [String]) { center.removePendingNotificationRequests(withIdentifiers: ids) }

    func add(_ spec: ReminderSpec) async throws {
        let content = UNMutableNotificationContent()
        content.title = spec.title
        content.body = spec.body
        content.sound = .default
        var comps = DateComponents(hour: spec.hour, minute: spec.minute)
        if let weekday = spec.weekday { comps.weekday = weekday }
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        try await center.add(UNNotificationRequest(identifier: spec.id, content: content, trigger: trigger))
    }
}
