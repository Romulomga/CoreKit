import StoreKit

/// Where the running binary came from. TestFlight runs the store binary, so the collection policy lets it
/// collect (the owner checks events there before a release), and its StoreKit is the sandbox: accelerated
/// renewals and test purchases reach the revenue reports as if they were sales (one tester's device made a
/// month's revenue look six times bigger). Sent as a user property, it lets every report leave them out.
public enum Distribution: String, Sendable, CaseIterable {
    case appStore = "app_store"
    case testFlight = "testflight"
    case xcode

    /// The store's own answer for this install. `nil` when StoreKit can't say (no network on the first
    /// launch): the property is then left as the last launch set it, never guessed.
    public static func current() async -> Distribution? {
        guard let result = try? await AppTransaction.shared else { return nil }

        switch result {
        case .verified(let transaction), .unverified(let transaction, _):
            return Distribution(environment: transaction.environment)
        }
    }

    init?(environment: AppStore.Environment) {
        switch environment {
        case .production: self = .appStore
        case .sandbox: self = .testFlight
        case .xcode: self = .xcode
        default: return nil
        }
    }
}
