import Foundation
import Testing

/// Which Firebase product is linked is the whole difference: `FirebaseAnalytics` brings along what reads the advertising
/// id, and `FirebaseAnalyticsCore` is the same module without it. Both compile alike, so only the manifest tells.
struct AdvertisingIdTests {
    @Test func analyticsComesWithoutWhatReadsTheAdvertisingId() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let manifest = try String(contentsOf: root.appending(path: "Package.swift"), encoding: .utf8)

        #expect(manifest.contains(#"name: "FirebaseAnalyticsCore""#))
        #expect(!manifest.contains(#"name: "FirebaseAnalytics""#) && !manifest.contains("IdentitySupport"))
    }
}
