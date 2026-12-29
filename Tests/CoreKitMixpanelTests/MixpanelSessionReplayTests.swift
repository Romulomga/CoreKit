#if Mixpanel
@testable import CoreKitAnalytics
import MixpanelSessionReplay
import os
import Testing
@testable import CoreKitMixpanel

/// Records, in order, what the recorder asks of the SDK. Stands in for `MPSessionReplay`, so no test starts the real one.
@MainActor
private final class FakeReplayEngine: ReplayEngine {
    private(set) var calls: [String] = []

    func start() {
        calls.append("start")
    }

    func stop() {
        calls.append("stop")
    }

    func identify(_ distinctID: String) {
        calls.append("identify:\(distinctID)")
    }
}

/// A log that `@Sendable` closures can write to, for `applyUserID`, whose callbacks cross threads.
private final class CallLog: Sendable {
    private let storage = OSAllocatedUnfairLock(initialState: [String]())

    var entries: [String] {
        storage.withLock { $0 }
    }

    func append(_ entry: String) {
        storage.withLock { $0.append(entry) }
    }
}

/// The recording behind the policy, the user's switch and the destination's identity. The twin of CoreKit-Android's
/// `MixpanelSessionReplayTest`.
@MainActor
struct MixpanelSessionReplayTests {
    /// Without a token there is nothing to record into, so the app gets the recorder that does nothing.
    @Test func withoutATokenTheRecorderIsTheNoop() {
        #expect(AnalyticsEngine.mixpanelWithReplay(token: nil).recorder is NoopSessionRecorder)
        #expect(AnalyticsEngine.mixpanelWithReplay(token: "").recorder is NoopSessionRecorder)
    }

    /// A build that doesn't collect only runs `stayOff()`, so the recorder never gets the SDK and its `start()`
    /// records nothing (the setup is made with a token: the recorder is a real one, not the Noop).
    @Test func withCollectionOffInTheBuildTheRecorderNeverGetsTheSdkAndStartRecordsNothing() {
        let setup = AnalyticsEngine.mixpanelWithReplay(token: "token")

        setup.engine.stayOff()
        setup.recorder.start()
        setup.recorder.stop()

        #expect(setup.recorder is GatedSessionRecorder)

        let late = FakeReplayEngine()
        (setup.recorder as? GatedSessionRecorder)?.attach(late)

        #expect(late.calls == [])
    }

    /// Nothing records until the app asks: attaching the SDK is not a start.
    @Test func theRecordingIsBornOffAndOnlyStartBeginsIt() {
        let engine = FakeReplayEngine()
        let recorder = GatedSessionRecorder()

        recorder.attach(engine)

        #expect(engine.calls == [])

        recorder.start()
        recorder.stop()

        #expect(engine.calls == ["start", "stop"])
    }

    /// A `start()` before the SDK is attached records nothing, and attaching later doesn't replay it.
    @Test func startBeforeTheSdkIsAttachedRecordsNothing() {
        let engine = FakeReplayEngine()
        let recorder = GatedSessionRecorder()

        recorder.start()
        recorder.attach(engine)

        #expect(engine.calls == [])
    }

    /// With the user's switch off, `start()` records nothing.
    @Test func withTheSwitchOffStartRecordsNothing() {
        let engine = FakeReplayEngine()
        let recorder = GatedSessionRecorder()
        recorder.attach(engine)

        recorder.setEnabled(false)
        recorder.start()

        #expect(engine.calls == [])
    }

    /// Turning the switch off while recording stops it, and a later `start()` stays off.
    @Test func turningTheSwitchOffMidwayStopsTheRecording() {
        let engine = FakeReplayEngine()
        let recorder = GatedSessionRecorder()
        recorder.attach(engine)

        recorder.start()
        recorder.setEnabled(false)
        recorder.start()

        #expect(engine.calls == ["start", "stop"])
    }

    /// Turning the switch back on doesn't record by itself: it waits for the app's next `start()`.
    @Test func turningTheSwitchBackOnLetsStartRecordAgain() {
        let engine = FakeReplayEngine()
        let recorder = GatedSessionRecorder()
        recorder.attach(engine)
        recorder.setEnabled(false)

        recorder.setEnabled(true)

        #expect(engine.calls == [])

        recorder.start()

        #expect(engine.calls == ["start"])
    }

    /// The recorder hands the identity it gets to the SDK, as is.
    @Test func theRecorderPassesTheIdentityToTheSdk() {
        let engine = FakeReplayEngine()
        let recorder = GatedSessionRecorder()
        recorder.attach(engine)

        recorder.identify("42")

        #expect(engine.calls == ["identify:42"])
    }

    /// Signing in hands the new `distinct_id` to the recording, and signing out hands it the new anonymous one. The id
    /// is read in the completion, because Mixpanel finishes both in the background.
    @Test func signingInAndOutHandsTheNewIdentityToTheRecording() {
        let log = CallLog()
        let distinctID = OSAllocatedUnfairLock(initialState: "anon-1")

        func apply(_ id: String?) {
            applyUserID(
                id,
                identify: { id, completion in
                    log.append("identify:\(id)")
                    distinctID.withLock { $0 = id }
                    completion()
                },
                reset: { completion in
                    log.append("reset")
                    distinctID.withLock { $0 = "anon-2" }
                    completion()
                },
                distinctID: { distinctID.withLock { $0 } },
                onIdentityChange: { log.append("recording:\($0)") }
            )
        }

        apply("42")
        apply(nil)

        #expect(log.entries == ["identify:42", "recording:42", "reset", "recording:anon-2"])
    }

    /// By default the mask covers every text, image, web view and map (the SDK's own default); with `maskAllText`
    /// off, only what the app can't mark itself is covered: images, web views and maps.
    @Test func theMaskCoversAllTextByDefaultAndOnlyImagesWebAndMapsWhenTheAppMasksThePersonsData() {
        #expect(autoMaskedViews(maskAllText: true) == [.image, .text, .web, .map])
        #expect(autoMaskedViews(maskAllText: false) == [.image, .web, .map])
    }
}
#endif
