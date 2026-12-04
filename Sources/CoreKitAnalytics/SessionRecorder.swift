/// Session recording: the app says when a stretch is worth watching (a sign-up, a checkout), the engine knows how to
/// record. Screens never see the SDK. It sits behind the same collection policy and the same user switch as analytics:
/// with collection off, `start()` records nothing. Twin of CoreKit-Android's `SessionRecorder`.
public protocol SessionRecorder: Sendable {
    /// Starts, or resumes after the background; does nothing while recording or with collection off.
    @MainActor func start()

    /// Stops; does nothing when not recording.
    @MainActor func stop()
}

/// A build that doesn't collect, or an app without recording: nothing records.
public struct NoopSessionRecorder: SessionRecorder {
    public init() {}

    public func start() {}

    public func stop() {}
}
