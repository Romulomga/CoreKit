import Foundation
import UserNotifications
import os

/// What a screen or a model asks of the reminders; a test hands them `RecordingReminderScheduler` instead.
@MainActor
public protocol ReminderScheduling: AnyObject {
    func permission() async -> ReminderPermission

    /// Shows the system's question, once in the app's life: after an answer it only reports it. Ask when the person has
    /// just made something worth being reminded of, not on launch.
    @discardableResult
    func requestPermission() async -> ReminderPermission

    /// Makes `reminders` the only ones pending.
    func replaceAll(with reminders: [Reminder]) async
}

/// Local notifications from one list: the app works out every reminder it wants now and hands over all of them. Twin of
/// CoreKit-Android's `ReminderScheduler`.
///
/// Scheduling one at a time is what goes wrong: a record changes, and somewhere a reminder for the old value is still
/// waiting to ring. Replacing everything on each change, and when the app opens, leaves nothing behind to forget.
///
/// - The system keeps 64 pending requests per app and silently drops the rest, so only the nearest are scheduled. The
///   others go in the next time the app calls `replaceAll`.
/// - Without permission nothing is scheduled, and what was pending goes away: turned on again in the system's settings, an
///   old list would start ringing by itself.
@MainActor
public final class ReminderScheduler: ReminderScheduling {
    /// The most the system keeps for one app.
    public static let systemLimit = 64

    private static let logger = Logger(subsystem: "CoreKit", category: "Reminders")

    private let gateway: any NotificationGateway
    private let identifierPrefix: String
    private let limit: Int
    private let options: UNAuthorizationOptions
    private let calendar: () -> Calendar
    private let now: () -> ReminderTime
    private var replacing: Task<Void, Never>?

    /// - Parameters:
    ///   - identifierPrefix: what marks a pending request as this scheduler's. Requests without it, the app's own or
    ///     another scheduler's, are never touched.
    ///   - limit: how many to keep scheduled, up to `systemLimit`. The default leaves a few for the app's other requests.
    ///   - options: what the permission question asks for.
    public convenience init(
        identifierPrefix: String = "corekit.reminder.",
        limit: Int = 60,
        options: UNAuthorizationOptions = [.alert, .sound]
    ) {
        self.init(
            gateway: SystemNotificationGateway(),
            identifierPrefix: identifierPrefix,
            limit: limit,
            options: options,
            now: { ReminderTime(Date()) }
        )
    }

    init(
        gateway: any NotificationGateway,
        identifierPrefix: String = "corekit.reminder.",
        limit: Int = 60,
        options: UNAuthorizationOptions = [.alert, .sound],
        calendar: @escaping () -> Calendar = { .current },
        now: @escaping () -> ReminderTime
    ) {
        self.gateway = gateway
        self.identifierPrefix = identifierPrefix
        self.limit = min(limit, Self.systemLimit)
        self.options = options
        self.calendar = calendar
        self.now = now
    }

    public func permission() async -> ReminderPermission {
        ReminderPermission(await gateway.authorizationStatus())
    }

    @discardableResult
    public func requestPermission() async -> ReminderPermission {
        do {
            _ = try await gateway.requestAuthorization(options)
        } catch {
            Self.logger.error("notification permission request failed: \(error.localizedDescription, privacy: .public)")
        }

        return await permission()
    }

    /// One replacement at a time, in the order they were asked for. Two crossing each other would mix their lists: the
    /// older one, still waiting for the system, would add its reminders after the newer one cleaned up.
    public func replaceAll(with reminders: [Reminder]) async {
        let previous = replacing
        let task = Task {
            await previous?.value
            await replace(with: reminders)
        }

        replacing = task

        await task.value
    }

    private func replace(with reminders: [Reminder]) async {
        let pending = await gateway.pendingIdentifiers().filter { $0.hasPrefix(identifierPrefix) }
        gateway.removePending(pending)

        guard await permission() == .allowed else { return }

        for reminder in Self.nearest(reminders, after: now(), limit: limit) {
            do {
                try await gateway.add(request(for: reminder))
            } catch {
                Self.logger.error("a reminder was not scheduled: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// The first `limit` still to come. One whose minute has arrived is past: the system would never fire it.
    static func nearest(_ reminders: [Reminder], after now: ReminderTime, limit: Int) -> [Reminder] {
        Array(
            reminders
                .filter { $0.fireAt > now }
                .sorted { ($0.fireAt, $0.id) < ($1.fireAt, $1.id) }
                .prefix(limit)
        )
    }

    private func request(for reminder: Reminder) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.sound = .default
        content.threadIdentifier = reminder.category
        content.categoryIdentifier = reminder.category
        content.userInfo = ReminderTap.userInfo(for: reminder)

        // No time zone in the components: the trigger follows the clock of wherever the phone is.
        let trigger = UNCalendarNotificationTrigger(dateMatching: reminder.fireAt.dateComponents(on: calendar()), repeats: false)

        return UNNotificationRequest(identifier: identifierPrefix + reminder.id, content: content, trigger: trigger)
    }
}

extension ReminderPermission {
    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined: self = .notAsked
        case .denied: self = .denied
        case .authorized, .provisional, .ephemeral: self = .allowed
        @unknown default: self = .denied
        }
    }
}

// MARK: - The system

/// `UNUserNotificationCenter`, cut down to what the scheduler uses. A test can't reach the real one: it needs an app
/// around it.
@MainActor
protocol NotificationGateway: AnyObject {
    func authorizationStatus() async -> UNAuthorizationStatus

    func requestAuthorization(_ options: UNAuthorizationOptions) async throws -> Bool

    func pendingIdentifiers() async -> [String]

    func removePending(_ identifiers: [String])

    func add(_ request: UNNotificationRequest) async throws
}

@MainActor
private final class SystemNotificationGateway: NotificationGateway {
    /// Looked up on use: an app that never schedules anything never starts the notification center.
    private var center: UNUserNotificationCenter { .current() }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization(_ options: UNAuthorizationOptions) async throws -> Bool {
        try await center.requestAuthorization(options: options)
    }

    func pendingIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func removePending(_ identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }
}
