import SwiftUI

#if Mixpanel
internal import Mixpanel
internal import MixpanelSessionReplay
#endif

/// The Mixpanel engine and its session recorder, built together by `AnalyticsEngine.mixpanelWithReplay`.
public struct MixpanelReplaySetup {
    /// What the app passes to `Analytics.start(engines:policy:)`.
    public let engine: AnalyticsEngine
    /// What the app calls around the stretch it wants to watch.
    public let recorder: any SessionRecorder
}

#if Mixpanel
extension AnalyticsEngine {
    /// `mixpanel(token:)` with Mixpanel's session recording: the same engine and a `SessionRecorder` the app calls in
    /// the stretch it wants to watch. The recording follows the same policy and the same switch (off, nothing records;
    /// turned off midway, it stops; back on, it waits for the app's next `start()`), and the same identity (every
    /// `identify` and `reset` reaches it). Twin of CoreKit-Android's `MixpanelMonitoring.startWithReplay`.
    ///
    /// - Parameters:
    ///   - replayOverMobileData: `false` (the SDK's default) sends only on Wi-Fi; `true` also on mobile data.
    ///   - maskAllText: `true` (the SDK's default) covers every text, image, web view and map; `false` lets the
    ///     screen's fixed text show, and the app hides the person's data with `sessionReplaySensitive()`.
    public static func mixpanelWithReplay(
        token: String?,
        flushInterval: Double = 60,
        screenEvent: MixpanelScreenEvent = .standard,
        replayOverMobileData: Bool = false,
        maskAllText: Bool = true
    ) -> MixpanelReplaySetup {
        guard let token, !token.isEmpty else {
            return MixpanelReplaySetup(
                engine: .mixpanel(token: token, flushInterval: flushInterval, screenEvent: screenEvent),
                recorder: NoopSessionRecorder()
            )
        }

        let recorder = GatedSessionRecorder()
        let wifiOnly = !replayOverMobileData
        let masked = autoMaskedViews(maskAllText: maskAllText)

        let engine = AnalyticsEngine(name: "Mixpanel") {
            let mixpanel = startMixpanel(token: token, flushInterval: flushInterval)

            // Never records by itself (`recordingSessionsPercent: 0`): only the stretch the app asks for.
            let config = MPSessionReplayConfig(wifiOnly: wifiOnly, autoMaskedViews: masked, recordingSessionsPercent: 0)
            MPSessionReplay.initialize(token: token, distinctId: mixpanel.distinctId, config: config)
            recorder.attach(MixpanelReplayEngine())

            return MixpanelAnalyticsClient(screenEvent: screenEvent) { distinctID in
                Task { @MainActor in recorder.identify(distinctID) }
            }
        } setCollectionEnabled: { enabled in
            setMixpanelCollection(enabled)
            recorder.setEnabled(enabled)
        }

        return MixpanelReplaySetup(engine: engine, recorder: recorder)
    }
}

extension View {
    /// Hides the view in every session recording. SwiftUI's automatic mask is limited: on a screen that records with
    /// `maskAllText: false`, every field and every text with a person's data carries this.
    public func sessionReplaySensitive() -> some View {
        mpReplaySensitive(true)
    }
}

/// What the recorder asks of the SDK; the real one is `MPSessionReplay`, the tests swap it.
@MainActor
protocol ReplayEngine: AnyObject {
    func start()
    func stop()
    func identify(_ distinctID: String)
}

/// The recording behind the user's switch. It has no engine until the analytics engine starts (a build that doesn't
/// collect never gives it one): `start()` before that records nothing.
@MainActor
final class GatedSessionRecorder: SessionRecorder {
    private var engine: (any ReplayEngine)?
    /// The user's switch; on until the analytics engine says otherwise.
    private var isEnabled = true
    private var isRecording = false

    /// Built where the app lists its engines, before anything runs on the main actor.
    nonisolated init() {}

    func attach(_ engine: any ReplayEngine) {
        self.engine = engine
    }

    /// Asks the SDK again even while recording: it stops by itself in the background, and the app's `start()` on the
    /// way back is what resumes it (the SDK ignores a start while it records).
    func start() {
        guard isEnabled, let engine else { return }

        engine.start()
        isRecording = true
    }

    func stop() {
        guard isRecording else { return }

        engine?.stop()
        isRecording = false
    }

    /// Off stops what is recording; back on records nothing until the app's next `start()`.
    func setEnabled(_ enabled: Bool) {
        isEnabled = enabled

        if !enabled {
            stop()
        }
    }

    func identify(_ distinctID: String) {
        engine?.identify(distinctID)
    }
}

/// The `MPSessionReplay` the analytics engine initialized. Initialization is asynchronous: a `start()` before it
/// finishes finds no instance and records nothing.
@MainActor
final class MixpanelReplayEngine: ReplayEngine {
    /// The stretch the app asked for records whole; the sampling is the app's, which picks the stretch.
    private static let fullSession = 100.0

    func start() {
        MPSessionReplay.getInstance()?.startRecording(sessionsPercent: Self.fullSession)
    }

    func stop() {
        MPSessionReplay.getInstance()?.stopRecording()
    }

    func identify(_ distinctID: String) {
        MPSessionReplay.getInstance()?.identify(distinctId: distinctID)
    }
}

/// What the SDK's automatic mask covers.
func autoMaskedViews(maskAllText: Bool) -> Set<MPAutoMaskedViews> {
    let always: Set<MPAutoMaskedViews> = [.image, .web, .map]

    return maskAllText ? always.union([.text]) : always
}

/// A sign-in or sign-out: `identify` or `reset`, then the `distinct_id` left afterwards goes to `onIdentityChange`
/// (the recording doesn't follow Mixpanel by itself). Mixpanel finishes both in the background, so the id is read in
/// their completion.
func applyUserID(
    _ id: String?,
    identify: (String, @escaping @Sendable () -> Void) -> Void,
    reset: (@escaping @Sendable () -> Void) -> Void,
    distinctID: @escaping @Sendable () -> String,
    onIdentityChange: @escaping @Sendable (String) -> Void
) {
    let handOver: @Sendable () -> Void = { onIdentityChange(distinctID()) }

    if let id {
        identify(id, handOver)
    } else {
        reset(handOver)
    }
}
#else
extension AnalyticsEngine {
    /// What an app that forgot the trait sees, like the one of `mixpanel(token:)`.
    @available(*, unavailable, message: "Turn on CoreKit's Mixpanel trait: `traits: [Mixpanel]` in its package, in the project.yml.")
    public static func mixpanelWithReplay(
        token: String?,
        flushInterval: Double = 60,
        screenEvent: MixpanelScreenEvent = .standard,
        replayOverMobileData: Bool = false,
        maskAllText: Bool = true
    ) -> MixpanelReplaySetup {
        fatalError("Unavailable without the Mixpanel trait")
    }
}

extension View {
    /// What an app that forgot the trait sees. Never a silent copy of the view: what it hides is the person's data.
    @available(*, unavailable, message: "Turn on CoreKit's Mixpanel trait: `traits: [Mixpanel]` in its package, in the project.yml.")
    public func sessionReplaySensitive() -> some View {
        self
    }
}
#endif
