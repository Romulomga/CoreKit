import Foundation
import UserNotifications

/// One notification the app wants to show at a given time. Twin of CoreKit-Android's `Reminder`.
///
/// The text is final: what the person reads is what was written when it was scheduled, in the language of that moment.
public struct Reminder: Sendable, Hashable {
    /// Unique among the app's reminders. Scheduling the same id again replaces the one before.
    public let id: String

    /// What kind it is (`maintenance`, `documents`): it groups them on the lock screen, and on Android it is the channel
    /// the person can silence.
    public let category: String

    public let title: String

    public let body: String

    public let fireAt: ReminderTime

    /// What to open on a tap, usually one of the app's deep links.
    public let link: URL?

    public init(id: String, category: String, title: String, body: String, fireAt: ReminderTime, link: URL? = nil) {
        self.id = id
        self.category = category
        self.title = title
        self.body = body
        self.fireAt = fireAt
        self.link = link
    }
}

/// A time on the wall clock, with no time zone: a reminder for 9:00 rings at 9:00 wherever the person is. The
/// `LocalDateTime` of CoreKit-Android's `Reminder`.
public struct ReminderTime: Sendable, Hashable, Comparable {
    public let year: Int
    public let month: Int
    public let day: Int
    public let hour: Int
    public let minute: Int

    public init(year: Int, month: Int, day: Int, hour: Int, minute: Int = 0) {
        self.year = year
        self.month = month
        self.day = day
        self.hour = hour
        self.minute = minute
    }

    /// What the clock shows at `date` in the calendar's time zone.
    public init(_ date: Date, calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)

        self.init(
            year: parts.year ?? 0,
            month: parts.month ?? 0,
            day: parts.day ?? 0,
            hour: parts.hour ?? 0,
            minute: parts.minute ?? 0
        )
    }

    public static func < (lhs: ReminderTime, rhs: ReminderTime) -> Bool {
        lhs.parts.lexicographicallyPrecedes(rhs.parts)
    }

    private var parts: [Int] { [year, month, day, hour, minute] }

    var dateComponents: DateComponents {
        DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
    }
}

/// Whether the app may show notifications.
public enum ReminderPermission: Sendable, Hashable {
    /// The system hasn't asked yet: the app can still say why before it does.
    case notAsked

    /// Refused, or turned off later: only the system's settings bring it back.
    case denied

    case allowed
}

/// A reminder the person tapped, read back from the notification.
public struct ReminderTap: Sendable, Hashable {
    public let id: String
    public let category: String
    public let link: URL?

    /// `nil` when the notification isn't one of the scheduler's.
    public init?(_ response: UNNotificationResponse) {
        self.init(userInfo: response.notification.request.content.userInfo)
    }

    init?(userInfo: [AnyHashable: Any]) {
        guard let id = userInfo[Key.id] as? String, let category = userInfo[Key.category] as? String else { return nil }

        self.id = id
        self.category = category
        link = (userInfo[Key.link] as? String).flatMap(URL.init(string:))
    }

    static func userInfo(for reminder: Reminder) -> [AnyHashable: Any] {
        var userInfo: [AnyHashable: Any] = [Key.id: reminder.id, Key.category: reminder.category]
        userInfo[Key.link] = reminder.link?.absoluteString

        return userInfo
    }

    private enum Key {
        static let id = "corekit.reminder.id"
        static let category = "corekit.reminder.category"
        static let link = "corekit.reminder.link"
    }
}
