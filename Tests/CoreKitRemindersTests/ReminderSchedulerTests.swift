import CoreKitTesting
import Foundation
import Testing
import UserNotifications
@testable import CoreKitReminders

@MainActor
struct ReminderSchedulerTests {
    private let gateway = FakeNotificationGateway()
    private let now = ReminderTime(year: 2026, month: 12, day: 26, hour: 10)

    // MARK: - What is scheduled

    @Test func onlyTheNearestWithinTheLimitAreScheduledSoonestFirst() async {
        let reminders = (0..<80).map { reminder("\($0)", at: ReminderTime(year: 2027, month: 1 + $0 / 28, day: 1 + $0 % 28, hour: 9)) }

        await scheduler().replaceAll(with: reminders.shuffled())

        #expect(gateway.identifiers == (0..<60).map { "corekit.reminder.\($0)" })
    }

    /// The system drops what goes past 64 without a word.
    @Test func theLimitNeverGoesPastTheSystems() async {
        let reminders = (0..<80).map { reminder("\($0)", at: ReminderTime(year: 2027, month: 1 + $0 / 28, day: 1 + $0 % 28, hour: 9)) }

        await scheduler(limit: 100).replaceAll(with: reminders)

        #expect(gateway.pending.count == 64)
    }

    @Test func whatIsPastOrRightNowIsNotScheduled() async {
        await scheduler().replaceAll(with: [
            reminder("yesterday", at: ReminderTime(year: 2026, month: 12, day: 25, hour: 23)),
            reminder("now", at: now),
            reminder("in a minute", at: ReminderTime(year: 2026, month: 12, day: 26, hour: 10, minute: 1)),
        ])

        #expect(gateway.identifiers == ["corekit.reminder.in a minute"])
    }

    @Test func replacingTakesAwayTheOldOnesAndNobodyElses() async {
        gateway.pending = [request("another.library"), request("corekit.reminder.old")]

        await scheduler().replaceAll(with: [reminder("new")])

        #expect(gateway.identifiers == ["another.library", "corekit.reminder.new"])
    }

    @Test func oneTheSystemRefusesDoesNotCostTheOthers() async {
        gateway.refused = ["corekit.reminder.a"]

        await scheduler().replaceAll(with: [reminder("a"), reminder("b")])

        #expect(gateway.identifiers == ["corekit.reminder.b"])
    }

    /// Two changes in a row: the first is still waiting for the system when the second arrives.
    @Test func whenTwoReplacementsCrossTheLastListWins() async {
        let scheduler = scheduler()
        gateway.hold()

        let first = Task { await scheduler.replaceAll(with: [reminder("first")]) }
        await waitUntil { gateway.heldCount == 1 }

        let second = Task { await scheduler.replaceAll(with: [reminder("second")]) }
        #expect(await holdsThroughout(timeout: .milliseconds(200)) { gateway.pendingQueries == 1 })

        gateway.release()
        await first.value
        await second.value

        #expect(gateway.identifiers == ["corekit.reminder.second"])
    }

    // MARK: - What the person sees

    @Test func theNotificationCarriesTheTextAndRingsOnTheWallClock() async throws {
        await scheduler().replaceAll(with: [reminder("oil", link: URL(string: "acme://vehicle/1"))])

        let request = try #require(gateway.pending.first)
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)

        #expect(request.content.title == "Title oil")
        #expect(request.content.body == "Body oil")
        #expect(request.content.threadIdentifier == "maintenance")
        #expect(request.content.categoryIdentifier == "maintenance")
        #expect(trigger.dateComponents == DateComponents(year: 2027, month: 3, day: 31, hour: 9, minute: 0))
        #expect(trigger.dateComponents.timeZone == nil)
        #expect(!trigger.repeats)
    }

    @Test func aTapGivesBackWhatTheReminderWas() async throws {
        await scheduler().replaceAll(with: [reminder("oil", link: URL(string: "acme://vehicle/1")), reminder("plain")])

        let taps = gateway.pending.map { ReminderTap(userInfo: $0.content.userInfo) }

        #expect(taps.map(\.?.id) == ["oil", "plain"])
        #expect(taps.map(\.?.category) == ["maintenance", "maintenance"])
        #expect(taps.map(\.?.link) == [URL(string: "acme://vehicle/1"), nil])
        #expect(ReminderTap(userInfo: ["aps": "another library's"]) == nil)
    }

    // MARK: - Permission

    @Test(arguments: [UNAuthorizationStatus.denied, .notDetermined])
    func withoutPermissionNothingStaysScheduled(status: UNAuthorizationStatus) async {
        gateway.status = status
        gateway.pending = [request("corekit.reminder.old")]

        await scheduler().replaceAll(with: [reminder("new")])

        #expect(gateway.pending.isEmpty)
    }

    @Test(arguments: [
        (UNAuthorizationStatus.notDetermined, ReminderPermission.notAsked),
        (.denied, .denied),
        (.authorized, .allowed),
        (.provisional, .allowed),
        (.ephemeral, .allowed),
    ])
    func thePermissionIsWhatTheSystemSays(status: UNAuthorizationStatus, permission: ReminderPermission) async {
        gateway.status = status

        #expect(await scheduler().permission() == permission)
    }

    @Test func askingReturnsTheAnswer() async {
        gateway.status = .notDetermined
        gateway.answer = .denied

        #expect(await scheduler().requestPermission() == .denied)
        #expect(gateway.askedFor == [[.alert, .sound]])
    }

    @Test func aQuestionTheSystemCouldNotShowIsStillNotAsked() async {
        gateway.status = .notDetermined
        gateway.answer = nil

        #expect(await scheduler().requestPermission() == .notAsked)
    }

    // MARK: - The wall clock

    @Test func aTimeIsWhatTheClockShowsThere() throws {
        let instant = try Date("2026-12-27T01:30:00Z", strategy: .iso8601)
        var saoPaulo = Calendar(identifier: .gregorian)
        saoPaulo.timeZone = try #require(TimeZone(identifier: "America/Sao_Paulo"))

        #expect(ReminderTime(instant, calendar: saoPaulo) == ReminderTime(year: 2026, month: 12, day: 26, hour: 22, minute: 30))
    }

    /// The year of a phone in Thailand is 2569: compared with a reminder for 2027, today was already past it.
    @Test func aTimeIsGregorianWhateverTheCalendarOfThePhone() throws {
        let instant = try Date("2026-12-27T01:30:00Z", strategy: .iso8601)
        var bangkok = Calendar(identifier: .buddhist)
        bangkok.timeZone = try #require(TimeZone(identifier: "Asia/Bangkok"))

        #expect(ReminderTime(instant, calendar: bangkok) == ReminderTime(year: 2026, month: 12, day: 27, hour: 8, minute: 30))
    }

    /// The system reads the year of a trigger in the calendar of the phone: in the Buddhist or the Hebrew one a reminder for 2027 never rang,
    /// and in the Japanese one it was for 4045. Who answers here is the system's own trigger.
    @Test(arguments: [Calendar.Identifier.gregorian, .buddhist, .japanese, .hebrew, .persian, .islamicUmmAlQura])
    func aReminderRingsOnItsDayInEveryCalendar(identifier: Calendar.Identifier) async throws {
        let phone = Calendar(identifier: identifier)
        let gregorian = Calendar(identifier: .gregorian)
        let year = gregorian.component(.year, from: Date()) + 1
        let time = ReminderTime(year: year, month: 3, day: 31, hour: 9)

        await scheduler(on: phone).replaceAll(with: [reminder("oil", at: time)])

        let request = try #require(gateway.pending.first, "taken for past")
        let trigger = try #require(request.trigger as? UNCalendarNotificationTrigger)

        #expect(nextDate(of: trigger, on: phone) == gregorian.date(from: DateComponents(year: year, month: 3, day: 31, hour: 9)))
        // A calendar carries a time zone: with one in it, 9:00 would be the 9:00 of where it was scheduled.
        #expect(trigger.dateComponents.calendar == nil)
        #expect(trigger.dateComponents.timeZone == nil)
    }

    @Test func timesCompareFromTheYearDownToTheMinute() {
        let times = [
            ReminderTime(year: 2026, month: 12, day: 31, hour: 23, minute: 59),
            ReminderTime(year: 2027, month: 1, day: 30, hour: 23, minute: 59),
            ReminderTime(year: 2027, month: 2, day: 1, hour: 23, minute: 59),
            ReminderTime(year: 2027, month: 2, day: 2, hour: 8, minute: 59),
            ReminderTime(year: 2027, month: 2, day: 2, hour: 9, minute: 0),
            ReminderTime(year: 2027, month: 2, day: 2, hour: 9, minute: 1),
        ]

        #expect(times.shuffled().sorted() == times)
    }

    // MARK: - The recording double

    @Test func theDoubleKeepsEveryListAndAnswersOnce() async {
        let double = RecordingReminderScheduler(permission: .notAsked, answer: .denied)

        await double.replaceAll(with: [reminder("a")])
        await double.replaceAll(with: [reminder("b")])

        #expect(double.replacements.map { $0.map(\.id) } == [["a"], ["b"]])
        #expect(double.scheduled.map(\.id) == ["b"])
        #expect(await double.requestPermission() == .denied)

        double.answer = .allowed

        #expect(await double.requestPermission() == .denied)
        #expect(double.permissionRequests == 2)
    }

    // MARK: - Help

    private func scheduler(limit: Int = 60) -> ReminderScheduler {
        ReminderScheduler(gateway: gateway, limit: limit, now: { [now] in now })
    }

    /// Now, on a phone with that calendar.
    private func scheduler(on phone: Calendar) -> ReminderScheduler {
        ReminderScheduler(gateway: gateway, calendar: { phone }, now: { ReminderTime(Date(), calendar: phone) })
    }

    /// When the system would ring it, on a phone with that calendar.
    private func nextDate(of trigger: UNCalendarNotificationTrigger, on phone: Calendar) -> Date? {
        var parts = trigger.dateComponents
        parts.calendar = phone

        return UNCalendarNotificationTrigger(dateMatching: parts, repeats: false).nextTriggerDate()
    }

    private func reminder(
        _ id: String,
        at time: ReminderTime = ReminderTime(year: 2027, month: 3, day: 31, hour: 9),
        link: URL? = nil
    ) -> Reminder {
        Reminder(id: id, category: "maintenance", title: "Title \(id)", body: "Body \(id)", fireAt: time, link: link)
    }

    private func request(_ identifier: String) -> UNNotificationRequest {
        UNNotificationRequest(identifier: identifier, content: UNMutableNotificationContent(), trigger: nil)
    }
}
