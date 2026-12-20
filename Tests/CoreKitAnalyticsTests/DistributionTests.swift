@testable import CoreKitAnalytics
import CoreKitTesting
import StoreKit
import Testing

@MainActor
struct DistributionTests {
    private let storeBuild = LaunchContext(isDebugBuild: false, arguments: [])
    private let debugBuild = LaunchContext(isDebugBuild: true, arguments: [])

    @Test func theStoreEnvironmentNamesWhereTheBinaryCameFrom() {
        #expect(Distribution(environment: .production) == .appStore)
        #expect(Distribution(environment: .sandbox) == .testFlight, "TestFlight's StoreKit is the sandbox")
        #expect(Distribution(environment: .xcode) == .xcode)
    }

    @Test func theValuesAreTheOnesTheReportsFilterOn() {
        #expect(Distribution.allCases.map(\.rawValue) == ["app_store", "testflight", "xcode"])
    }

    @Test func runningEnginesReceiveTheDistributionAsAUserProperty() async {
        let client = RecordingAnalyticsClient()
        let hub = AnalyticsHub()

        hub.start(engines: [engine(client)], policy: .storeBuildsOnly, launch: storeBuild, distribution: report(.testFlight))

        #expect(await eventually { client.userProperties["distribution"] == "testflight" })
    }

    @Test func aDebugBuildNeverAsksWhereItCameFrom() async {
        let client = RecordingAnalyticsClient()
        let asked = Counter()
        let hub = AnalyticsHub()

        hub.start(engines: [engine(client)], policy: .storeBuildsOnly, launch: debugBuild, distribution: report(.xcode, counting: asked))

        #expect(await !eventually(timeout: .milliseconds(200)) { asked.value > 0 })
        #expect(client.userProperties.isEmpty)
    }

    @Test func switchedOffAtLaunchTheDistributionWaitsForTheSwitch() async {
        let client = RecordingAnalyticsClient()
        let hub = AnalyticsHub()

        hub.setCollectionEnabled(false)
        hub.start(engines: [engine(client)], policy: .storeBuildsOnly, launch: storeBuild, distribution: report(.appStore))

        #expect(await !eventually(timeout: .milliseconds(200)) { !client.userProperties.isEmpty })

        hub.setCollectionEnabled(true)

        #expect(await eventually { client.userProperties["distribution"] == "app_store" })
    }

    @Test func storeKitWithoutAnAnswerLeavesThePropertyAlone() async {
        let client = RecordingAnalyticsClient()
        let asked = Counter()
        let hub = AnalyticsHub()

        hub.start(engines: [engine(client)], policy: .storeBuildsOnly, launch: storeBuild, distribution: report(nil, counting: asked))

        #expect(await eventually { asked.value == 1 })
        #expect(client.userProperties.isEmpty, "never a guess")
    }

    @Test func theAppPicksThePropertyName() async {
        let client = RecordingAnalyticsClient()
        let hub = AnalyticsHub()
        let named = DistributionReport(propertyName: "install_source") { .appStore }

        hub.start(engines: [engine(client)], policy: .storeBuildsOnly, launch: storeBuild, distribution: named)

        #expect(await eventually { client.userProperties == ["install_source": "app_store"] })
    }

    private func engine(_ client: RecordingAnalyticsClient) -> AnalyticsEngine {
        AnalyticsEngine(name: "spy") { client }
    }

    private func report(_ distribution: Distribution?, counting counter: Counter = Counter()) -> DistributionReport {
        DistributionReport(propertyName: Analytics.defaultDistributionProperty) {
            await counter.increment()
            return distribution
        }
    }
}

@MainActor
private final class Counter: Sendable {
    private(set) var value = 0

    func increment() { value += 1 }
}
