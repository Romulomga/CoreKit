@testable import CoreKitNavigation
import Foundation
import SwiftUI
import Testing

/// A link closes the sheet or the cover that is open, and what was typed there went with it, without a question.
@MainActor
@Suite struct UnsavedFormTests {
    private let navigator = Navigator<TabRoute>(tab: .home)
    private let form = UUID()

    private var home: Coordinator<TabRoute> { navigator.coordinator(for: .home) }
    private var inbox: Coordinator<TabRoute> { navigator.coordinator(for: .inbox) }

    // MARK: - Over a tab

    @Test(arguments: [NavigationType.sheet, .fullScreenCover])
    func aLinkWaitsForTheFormToClose(type: NavigationType) async {
        home.navigate(to: .detail(1), type: type)
        navigator.holdLinks(forForm: form)

        navigator.open(.detail(2))

        #expect(home.sheetDestination ?? home.fullCoverDestination == .detail(1), "the form is still there")
        #expect(navigator.heldLink == .detail(2))

        home.dismissSheet()
        home.dismissFullCover()

        await waitUntil { home.destinations == [.detail(2)] }
        #expect(navigator.heldLink == nil)
    }

    /// The form covers the tabs: under it, nobody would see the other one come up.
    @Test func aLinkToAnotherTabWaitsToo() async {
        home.navigate(to: .detail(1), type: .sheet)
        navigator.holdLinks(forForm: form)

        navigator.open(.conversation(3))

        #expect(navigator.selection == .home)
        #expect(navigator.heldLink == .conversation(3))

        home.dismissSheet()

        await waitUntil { inbox.destinations == [.conversation(3)] }
        #expect(navigator.selection == .inbox)
    }

    @Test func withNothingUnsavedAnyMoreTheLinkOpens() async {
        home.navigate(to: .detail(1), type: .sheet)
        navigator.holdLinks(forForm: form)
        navigator.open(.detail(2))

        navigator.releaseLinks(ofForm: form)

        await waitUntil { home.destinations == [.detail(2)] }
        #expect(home.sheetDestination == nil, "closed by the link, as always")
    }

    @Test func ofTwoThatWaitTheLastOneOpens() async {
        home.navigate(to: .detail(1), type: .sheet)
        navigator.holdLinks(forForm: form)
        navigator.open(.detail(2))
        navigator.open(.detail(3))

        home.dismissSheet()

        await waitUntil { home.destinations == [.detail(3)] }
    }

    /// The form went away without saying so, as a sheet that was swiped down does: no link may wait for it for ever.
    @Test func aFormThatIsGoneHoldsNothing() async {
        home.navigate(to: .detail(1), type: .sheet)
        navigator.holdLinks(forForm: form)
        home.dismissSheet()

        navigator.open(.detail(2))

        #expect(home.destinations == [.detail(2)])
        #expect(navigator.heldLink == nil)
    }

    // MARK: - On the stack

    /// Something pushed over a form leaves it as it was, one step back.
    @Test func aPushedFormWaitsOnlyForWhatWouldTakeItAway() async {
        home.navigate(to: .detail(1))
        navigator.holdLinks(forForm: form)

        navigator.open(.detail(2))
        #expect(home.destinations == [.detail(1), .detail(2)])

        navigator.open(.home)
        #expect(home.destinations == [.detail(1), .detail(2)], "back to the root of the tab would drop it")
        #expect(navigator.heldLink == .home)

        home.pop(to: .detail(1))
        home.pop()

        await waitUntil { navigator.heldLink == nil }
        #expect(navigator.isAtRoot(.home))
    }

    @Test func aRouteThatReplacesTheStackWaitsForTheFormOnIt() async {
        navigator.switch(to: .inbox)
        inbox.navigate(to: .conversation(1))
        navigator.holdLinks(forForm: form)

        navigator.open(.conversation(1))
        #expect(navigator.heldLink == nil, "it is already what is in sight")

        navigator.open(.conversation(2))
        #expect(inbox.destinations == [.conversation(1)])
        #expect(navigator.heldLink == .conversation(2))

        inbox.pop()

        await waitUntil { inbox.destinations == [.conversation(2)] }
    }

    @Test func aFormAtTheRootOfATabHoldsNothing() {
        navigator.holdLinks(forForm: form)

        navigator.open(.detail(2))

        #expect(home.destinations == [.detail(2)], "the root stays under it")
    }

    /// The person went after the newer one: the older coming up later would take them away from it.
    @Test func aNewerLinkThatOpensForgetsTheOneThatWaited() async {
        home.navigate(to: .detail(1))
        navigator.holdLinks(forForm: form)
        navigator.open(.home)

        navigator.open(.detail(2))

        #expect(navigator.heldLink == nil)
        #expect(home.destinations == [.detail(1), .detail(2)])
    }

    // MARK: - With the other reason to wait

    @Test func theFormAndTheAppBothHaveToLetTheLinkGo() async {
        let readiness = Readiness()
        navigator.holdLinks(until: { readiness.isReady })
        home.navigate(to: .detail(1), type: .sheet)
        navigator.holdLinks(forForm: form)
        navigator.open(.detail(2))

        readiness.isReady = true
        await settle()
        #expect(navigator.heldLink == .detail(2), "ready, and the form is still open")
        #expect(home.sheetDestination == .detail(1))

        readiness.isReady = false
        await settle()
        home.dismissSheet()
        await settle()
        #expect(navigator.heldLink == .detail(2), "the form closed, and the app isn't ready")

        readiness.isReady = true
        await waitUntil { home.destinations == [.detail(2)] }
    }

    /// What waits for the session is the app's to open, whatever happens on the screens meanwhile.
    @Test func aLinkThatWaitsForTheAppIsLeftAlone() async {
        var isReady = false
        navigator.holdLinks(until: { isReady })
        navigator.open(.detail(2))
        isReady = true

        home.navigate(to: .detail(1))
        home.pop()
        await settle()
        #expect(navigator.heldLink == .detail(2), "nothing the condition reads told it changed")

        navigator.open(.conversation(1))
        #expect(navigator.heldLink == .detail(2), "opening another is no reason to forget it")
    }

    @Test func aDiscardedLinkIsNotOpenedByTheFormThatCloses() async {
        home.navigate(to: .detail(1), type: .sheet)
        navigator.holdLinks(forForm: form)
        navigator.open(.detail(2))

        navigator.discardHeldLink()
        home.dismissSheet()
        await settle()

        #expect(navigator.isAtRoot(.home))
    }

    @Test func aResetForgetsTheForms() {
        home.navigate(to: .detail(1), type: .sheet)
        navigator.holdLinks(forForm: form)

        navigator.reset()
        navigator.open(.detail(2))

        #expect(home.destinations == [.detail(2)])
    }

    // MARK: - From the form

    /// Pushed, and not over the tab: a test has no app around it, and a sheet doesn't open.
    @Test func theFormOnScreenSaysIt() async throws {
        let draft = Draft()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = UIHostingController(rootView: Shell(navigator: navigator, draft: draft))
        window.makeKeyAndVisible()
        defer { window.isHidden = true }

        home.navigate(to: .detail(1))
        await waitUntil { draft.isOnScreen }

        draft.hasChanges = true
        await settle()
        navigator.open(.home)
        #expect(navigator.heldLink == .home)
        #expect(home.destinations == [.detail(1)])

        draft.hasChanges = false
        await waitUntil { navigator.isAtRoot(.home) }
        #expect(navigator.heldLink == nil)
    }

    // MARK: - Help

    /// Long enough for what waits a turn to have happened.
    private func settle() async {
        try? await Task.sleep(for: .milliseconds(60))
    }
}

@MainActor
@Observable
private final class Draft {
    var hasChanges = false
    var isOnScreen = false
}

/// A tab with a form, the way an app has it.
private struct Shell: View {
    let navigator: Navigator<TabRoute>
    let draft: Draft

    var body: some View {
        TabNavigationRoot(navigator) {
            NavigationTab(TabRoute.home, screen: screen) {
                Text(verbatim: "Home")
            }
        }
    }

    @ViewBuilder
    private func screen(_ route: TabRoute) -> some View {
        if route == .detail(1) {
            Text(verbatim: "Form")
                .holdsLinks(while: draft.hasChanges)
                .onAppear { draft.isOnScreen = true }
        } else {
            Text(verbatim: "Screen")
        }
    }
}
