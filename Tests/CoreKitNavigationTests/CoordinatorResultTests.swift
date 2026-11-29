@testable import CoreKitNavigation
import Testing

/// A route that hands a value back to the screen that opened it (a client picker, a signature canvas): `navigate(to:
/// onResult:)` and `finish(with:)`. Without it the picker stayed a local `.sheet` with a closure, out of the navigation:
/// no route name for the analytics and the crash reports, and a second way of presenting a screen.
@MainActor
@Suite struct CoordinatorResultTests {

    // MARK: - Delivering

    @Test func aStandaloneSheetDeliversToItsOpenerAndCloses() {
        let coordinator = Coordinator<TestDestination>()
        let received = Recorder<String>()
        coordinator.navigate(to: .settings, type: .sheet) { (value: String) in received.append(value) }

        coordinator.finish(with: "Maria")

        #expect(received.items == ["Maria"])
        #expect(coordinator.sheetDestination == nil, "finishing closes the sheet")
    }

    @Test func aFullScreenCoverDeliversAndCloses() {
        let coordinator = Coordinator<TestDestination>()
        let received = Recorder<Int>()
        coordinator.navigate(to: .detail(1), type: .fullScreenCover) { (value: Int) in received.append(value) }

        coordinator.finish(with: 42)

        #expect(received.items == [42])
        #expect(coordinator.fullCoverDestination == nil)
    }

    @Test func aPushedScreenDeliversAndPops() {
        let coordinator = Coordinator<TestDestination>()
        coordinator.navigate(to: .detail(1))
        let received = Recorder<String>()
        coordinator.navigate(to: .settings) { (value: String) in received.append(value) }

        coordinator.finish(with: "ok")

        #expect(received.items == ["ok"])
        #expect(coordinator.destinations == [.detail(1)], "finishing pops the screen that delivered")
    }

    /// A sheet that is not standalone runs in a host of its own, with its own coordinator: the screen inside calls
    /// `finish` on that one, and the value still reaches whoever opened the sheet.
    @Test func aSheetInItsOwnHostDeliversToTheOpener() {
        let opener = Coordinator<TestDestination>()
        let received = Recorder<String>()
        opener.navigate(to: .settings, type: .sheet) { (value: String) in received.append(value) }
        let inside = Coordinator<TestDestination>(presentedBy: opener, as: .settings)

        inside.finish(with: "João")

        #expect(received.items == ["João"])
        #expect(opener.sheetDestination == nil)
    }

    @Test func aCoverInItsOwnHostDeliversToTheOpener() {
        let opener = Coordinator<TestDestination>()
        let received = Recorder<String>()
        opener.navigate(to: .detail(3), type: .fullScreenCover) { (value: String) in received.append(value) }
        let inside = Coordinator<TestDestination>(presentedBy: opener, as: .detail(3))

        inside.finish(with: "assinatura")

        #expect(received.items == ["assinatura"])
        #expect(opener.fullCoverDestination == nil)
    }

    /// A screen pushed inside the sheet's own stack (a two-step picker) finishes the whole sheet.
    @Test func aScreenPushedInsideTheSheetFinishesTheSheet() {
        let opener = Coordinator<TestDestination>()
        let received = Recorder<Int>()
        opener.navigate(to: .settings, type: .sheet) { (value: Int) in received.append(value) }
        let inside = Coordinator<TestDestination>(presentedBy: opener, as: .settings)
        inside.navigate(to: .detail(2))

        inside.finish(with: 7)

        #expect(received.items == [7])
        #expect(opener.sheetDestination == nil)
    }

    @Test func theHandlerRunsOnce() {
        let coordinator = Coordinator<TestDestination>()
        let received = Recorder<String>()
        coordinator.navigate(to: .settings, type: .sheet) { (value: String) in received.append(value) }

        coordinator.finish(with: "first")
        coordinator.finish(with: "second")

        #expect(received.items == ["first"], "a double tap on the picker delivers once")
    }

    // MARK: - Nothing to deliver

    @Test func closingWithoutChoosingDeliversNothing() {
        let coordinator = Coordinator<TestDestination>()
        let received = Recorder<String>()
        coordinator.navigate(to: .settings, type: .sheet) { (value: String) in received.append(value) }

        coordinator.dismissSheet()
        coordinator.finish(with: "late")

        #expect(received.items.isEmpty, "a sheet swiped away calls no one")
    }

    /// The same route opened again without `onResult` must not reach the handler of the time before.
    @Test func reopeningWithoutAHandlerForgetsTheOldOne() {
        let coordinator = Coordinator<TestDestination>()
        let received = Recorder<String>()
        coordinator.navigate(to: .settings, type: .sheet) { (value: String) in received.append(value) }
        coordinator.dismissSheet()

        coordinator.navigate(to: .settings, type: .sheet)
        coordinator.finish(with: "stale")

        #expect(received.items.isEmpty)
        #expect(coordinator.sheetDestination == .settings, "without a handler, finish leaves the screen as it is")
    }

    @Test func aPoppedScreenForgetsItsHandler() {
        let coordinator = Coordinator<TestDestination>()
        let received = Recorder<String>()
        coordinator.navigate(to: .settings) { (value: String) in received.append(value) }

        coordinator.pop()
        coordinator.navigate(to: .settings)
        coordinator.finish(with: "stale")

        #expect(received.items.isEmpty)
    }

    /// The route back by another way than `navigate` (a deep link that replaces the stack) is a new screen: the
    /// handler of the sheet swiped away before is not its caller.
    @Test func aRouteBackByAnotherWayForgetsTheOldHandler() {
        let coordinator = Coordinator<TestDestination>()
        let received = Recorder<String>()
        coordinator.navigate(to: .settings, type: .sheet) { (value: String) in received.append(value) }
        coordinator.dismissSheet()

        coordinator.replaceAll(with: .settings)
        coordinator.finish(with: "stale")

        #expect(received.items.isEmpty)
        #expect(coordinator.destinations == [.settings])
    }

    /// A push the interceptor took never landed here (an iPad split shows it beside the list): its handler goes, and the
    /// same route pushed later by a link is not its caller.
    @Test func aPushTheInterceptorTookKeepsNoHandler() {
        let coordinator = Coordinator<TestDestination>()
        coordinator.pushInterceptor = { $0 == .settings }
        let received = Recorder<String>()
        coordinator.navigate(to: .settings) { (value: String) in received.append(value) }

        coordinator.pushInterceptor = nil
        coordinator.replaceAll(with: .settings)
        coordinator.finish(with: "stale")

        #expect(received.items.isEmpty)
    }

    @Test func aValueOfAnotherTypeIsNotDelivered() {
        let coordinator = Coordinator<TestDestination>()
        let received = Recorder<String>()
        coordinator.navigate(to: .settings, type: .sheet) { (value: String) in received.append(value) }

        coordinator.finish(with: 3)

        #expect(received.items.isEmpty)
        #expect(coordinator.sheetDestination == .settings, "the wrong type leaves the picker open")
    }

    @Test func finishWithNothingOpenDoesNothing() {
        let coordinator = Coordinator<TestDestination>()
        coordinator.navigate(to: .detail(1))

        coordinator.finish(with: "nobody")

        #expect(coordinator.destinations == [.detail(1)])
    }
}
