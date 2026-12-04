import CoreKitAnalytics

/// Keeps the `start`/`stop` calls in order, for asserting when an app records. Twin of CoreKit-Android's
/// `RecordingSessionRecorder`.
@MainActor
public final class RecordingSessionRecorder: SessionRecorder {
    public enum Call: Sendable, Hashable {
        case start, stop
    }

    public private(set) var calls: [Call] = []

    public init() {}

    public func start() {
        calls.append(.start)
    }

    public func stop() {
        calls.append(.stop)
    }
}
