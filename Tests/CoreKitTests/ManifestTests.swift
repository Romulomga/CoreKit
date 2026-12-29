import Foundation
import Testing

/// SwiftPM downloads every package this one declares for any app that resolves it, used or not, unless the package hangs
/// on a trait that is off. One product without its condition, even in a test target, may bring the whole SDK back to
/// everyone, and nothing fails: the app only downloads more.
struct ManifestTests {
    @Test func everySDKHangsOnATrait() throws {
        let root = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let manifest = try String(contentsOf: root.appending(path: "Package.swift"), encoding: .utf8)
        let products = manifest.matches(of: /\.product\((?:[^()]|\([^()]*\))*\)/).map { String($0.output) }

        #expect(!products.isEmpty)
        #expect(products.filter { !$0.contains("condition: .when(traits: [") } == [])
    }
}
