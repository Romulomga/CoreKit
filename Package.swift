// swift-tools-version: 6.0

import PackageDescription

// One package, one library per concern: an app links only the products it imports, and only
// those get compiled. SwiftPM still downloads every dependency declared here (Firebase,
// Mixpanel) for any app that resolves the package, but never builds one the app doesn't use.

let package = Package(
    name: "CoreKit",
    // macOS only for CoreKitArchitecture: the architecture rules read source files and run with
    // `swift test` on the Mac in seconds, without building an app. No other target is built for macOS.
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "CoreKit", targets: ["CoreKit"]),
        .library(name: "CoreKitNavigation", targets: ["CoreKitNavigation"]),
        .library(name: "CoreKitAnalytics", targets: ["CoreKitAnalytics"]),
        .library(name: "CoreKitFirebase", targets: ["CoreKitFirebase"]),
        .library(name: "CoreKitMixpanel", targets: ["CoreKitMixpanel"]),
        .library(name: "CoreKitStore", targets: ["CoreKitStore"]),
        .library(name: "CoreKitReview", targets: ["CoreKitReview"]),
        .library(name: "CoreKitPersistence", targets: ["CoreKitPersistence"]),
        .library(name: "CoreKitNetwork", targets: ["CoreKitNetwork"]),
        .library(name: "CoreKitSync", targets: ["CoreKitSync"]),
        .library(name: "CoreKitBackup", targets: ["CoreKitBackup"]),
        .library(name: "CoreKitReminders", targets: ["CoreKitReminders"]),
        .library(name: "CoreKitTesting", targets: ["CoreKitTesting"]),
        .library(name: "CoreKitArchitecture", targets: ["CoreKitArchitecture"]),
    ],
    dependencies: [
        .package(url: "https://github.com/firebase/firebase-ios-sdk", from: "12.15.0"),
        .package(url: "https://github.com/mixpanel/mixpanel-swift", from: "7.2.0"),
        .package(url: "https://github.com/mixpanel/mixpanel-ios-session-replay-package", from: "2.1.0"),
    ],
    targets: [
        .target(name: "CoreKit"),
        .target(name: "CoreKitNavigation", dependencies: ["CoreKit"]),
        .target(name: "CoreKitAnalytics"),
        .target(
            name: "CoreKitFirebase",
            dependencies: [
                "CoreKitAnalytics",
                // The same module as `FirebaseAnalytics`, without what reads the advertising id.
                .product(name: "FirebaseAnalyticsCore", package: "firebase-ios-sdk"),
                .product(name: "FirebaseCrashlytics", package: "firebase-ios-sdk"),
            ]
        ),
        .target(
            name: "CoreKitMixpanel",
            dependencies: [
                "CoreKitAnalytics",
                .product(name: "Mixpanel", package: "mixpanel-swift"),
                .product(name: "MixpanelSessionReplay", package: "mixpanel-ios-session-replay-package"),
            ]
        ),
        .target(name: "CoreKitStore"),
        .target(name: "CoreKitReview"),
        .target(name: "CoreKitPersistence"),
        .target(name: "CoreKitNetwork"),
        .target(name: "CoreKitSync"),
        .target(name: "CoreKitBackup"),
        .target(name: "CoreKitReminders"),
        .target(name: "CoreKitTesting", dependencies: ["CoreKitAnalytics", "CoreKitStore", "CoreKitReminders", "CoreKitArchitecture"]),
        // Foundation only, iOS and macOS: an app's architecture tests can live in a macOS package.
        .target(name: "CoreKitArchitecture"),

        .testTarget(name: "CoreKitTests", dependencies: ["CoreKit", "CoreKitTesting"]),
        .testTarget(name: "CoreKitNavigationTests", dependencies: ["CoreKitNavigation"]),
        .testTarget(name: "CoreKitAnalyticsTests", dependencies: ["CoreKitAnalytics", "CoreKitTesting"]),
        .testTarget(
            name: "CoreKitFirebaseTests",
            dependencies: [
                "CoreKitFirebase",
                "CoreKitAnalytics",
                .product(name: "FirebaseCore", package: "firebase-ios-sdk"),
            ]
        ),
        .testTarget(
            name: "CoreKitMixpanelTests",
            dependencies: [
                "CoreKitMixpanel",
                "CoreKitAnalytics",
                .product(name: "MixpanelSessionReplay", package: "mixpanel-ios-session-replay-package"),
            ]
        ),
        .testTarget(name: "CoreKitStoreTests", dependencies: ["CoreKitStore", "CoreKitTesting"]),
        .testTarget(name: "CoreKitReviewTests", dependencies: ["CoreKitReview"]),
        .testTarget(name: "CoreKitSyncTests", dependencies: ["CoreKitSync", "CoreKitTesting"]),
        // The fixtures are backups written by the Android twin and by the `zip` command.
        .testTarget(name: "CoreKitBackupTests", dependencies: ["CoreKitBackup"], resources: [.copy("Fixtures")]),
        .testTarget(name: "CoreKitRemindersTests", dependencies: ["CoreKitReminders", "CoreKitTesting"]),
        .testTarget(name: "CoreKitPersistenceTests", dependencies: ["CoreKitPersistence"]),
        .testTarget(name: "CoreKitNetworkTests", dependencies: ["CoreKitNetwork"]),
        .testTarget(name: "CoreKitTestingTests", dependencies: ["CoreKitTesting"]),
        .testTarget(name: "CoreKitArchitectureTests", dependencies: ["CoreKitArchitecture"]),
    ]
)
