import CoreKitReminders
import Foundation
import Testing

/// From outside the module, the way an app sees it.
struct ReminderTapTests {
    /// Only the system makes the response a tap comes in: without a way to make the tap itself, what an app does with one had no test.
    @Test func anAppMakesOneInItsTests() {
        let link = URL(string: "acme://vehicle/1")
        let tap = ReminderTap(id: "oil", category: "maintenance", link: link)

        #expect(tap.id == "oil")
        #expect(tap.category == "maintenance")
        #expect(tap.link == link)
        #expect(ReminderTap(id: "oil", category: "maintenance").link == nil)
    }
}
