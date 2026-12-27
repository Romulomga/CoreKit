import CoreKitReminders

/// Reminders that go nowhere, for tests of what an app schedules and when it asks for permission.
@MainActor
public final class RecordingReminderScheduler: ReminderScheduling {
    /// What the system says now.
    public var currentPermission: ReminderPermission

    /// What the person answers when asked. Only counts while the permission is `.notAsked`, as in the system.
    public var answer: ReminderPermission

    /// Every list handed over, in order.
    public private(set) var replacements: [[Reminder]] = []

    public private(set) var permissionRequests = 0

    /// The last list handed over: what would be pending now.
    public var scheduled: [Reminder] { replacements.last ?? [] }

    public init(permission: ReminderPermission = .allowed, answer: ReminderPermission = .allowed) {
        currentPermission = permission
        self.answer = answer
    }

    public func permission() async -> ReminderPermission {
        currentPermission
    }

    @discardableResult
    public func requestPermission() async -> ReminderPermission {
        permissionRequests += 1

        if currentPermission == .notAsked { currentPermission = answer }

        return currentPermission
    }

    public func replaceAll(with reminders: [Reminder]) async {
        replacements.append(reminders)
    }
}
