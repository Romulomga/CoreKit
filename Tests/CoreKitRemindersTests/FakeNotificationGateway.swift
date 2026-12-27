import UserNotifications
@testable import CoreKitReminders

/// The notification center, made up: what is pending, what the person allowed, and a gate to hold an answer.
@MainActor
final class FakeNotificationGateway: NotificationGateway {
    struct Refused: Error {}

    var status: UNAuthorizationStatus = .authorized

    /// What the status becomes when the person answers; `nil` is a question the system failed to show.
    var answer: UNAuthorizationStatus? = .authorized

    /// Identifiers `add` refuses.
    var refused: Set<String> = []

    var pending: [UNNotificationRequest] = []

    private(set) var askedFor: [UNAuthorizationOptions] = []

    /// Calls to `pendingIdentifiers()`, held ones included.
    private(set) var pendingQueries = 0

    private var isHolding = false
    private var held: [CheckedContinuation<Void, Never>] = []

    var identifiers: [String] { pending.map(\.identifier) }

    var heldCount: Int { held.count }

    func hold() {
        isHolding = true
    }

    func release() {
        isHolding = false
        held.forEach { $0.resume() }
        held = []
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        status
    }

    func requestAuthorization(_ options: UNAuthorizationOptions) async throws -> Bool {
        askedFor.append(options)

        guard let answer else { throw Refused() }

        if status == .notDetermined { status = answer }

        return status == .authorized
    }

    func pendingIdentifiers() async -> [String] {
        pendingQueries += 1
        let answer = identifiers

        if isHolding { await withCheckedContinuation { held.append($0) } }

        return answer
    }

    func removePending(_ identifiers: [String]) {
        pending.removeAll { identifiers.contains($0.identifier) }
    }

    func add(_ request: UNNotificationRequest) async throws {
        if refused.contains(request.identifier) { throw Refused() }

        pending.removeAll { $0.identifier == request.identifier }
        pending.append(request)
    }
}
