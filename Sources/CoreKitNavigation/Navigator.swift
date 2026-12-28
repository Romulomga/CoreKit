import Foundation
import Observation

// MARK: - DeepLinkDestination

/// A route that can be built from a URL, for `Navigator.open(_:)` with a URL. The app keeps its own URL grammar here
/// (`init?(url:)`); nil is a URL the app handles itself (a web page, a tool) or ignores.
public protocol DeepLinkDestination: NavigableDestination {
    init?(url: URL)
}

// MARK: - Navigator

/// The app's whole navigation: the bottom stack (`root`: the auth flow of a login-gated app, under the main tab's
/// cover) and one stack per tab or sidebar section, created the first time it is asked for. Every destination says
/// where it lives (`NavigableDestination.tab`), so `open(_:)` takes a route from anywhere (a deep link, a push, a
/// shortcut) to the right stack, switching tabs when needed. Twin of CoreKit-Android's `Navigator`.
///
/// Owned once, above everything (the app's root), and put in the environment by `TabNavigationRoot(navigator:)`: a
/// cover presented by `root` inherits it, so the main tab of a login-gated app reads the same navigator as the auth
/// flow underneath. Screens keep navigating through their host's `Coordinator` in the environment.
@MainActor
@Observable
public final class Navigator<D: NavigableDestination> {

    // MARK: - State

    /// The bottom stack. A tab-only app never uses it.
    public let root: Coordinator<D>

    /// The selected tab, which `TabNavigationRoot` binds to; screens may also read it from the environment.
    public let tabs: TabNavigation<D>

    /// A route that arrived while links were held (`holdLinks(until:)`), or that would have closed a form with something typed
    /// (`holdsLinks(while:)`); it opens once it may. Of two, the last one: it is where the person wants to go now.
    public private(set) var heldLink: D?

    private let firstTab: D

    /// Created on demand, never observed: asking for a stack while a view's body runs is no state change.
    @ObservationIgnored private var stacks: [D: Coordinator<D>] = [:]

    @ObservationIgnored private var isReady: (@MainActor () -> Bool)?

    /// The forms with something typed, each with the screen it was in when it said so.
    @ObservationIgnored private var unsavedForms: [UUID: OpenScreen<D>] = [:]

    /// The held route waits for one of those forms, and not for the app (`holdLinks(until:)`).
    @ObservationIgnored private var waitsForForm = false

    // MARK: - Init

    /// - Parameters:
    ///   - tab: The tab selected at launch (and again after `reset()`).
    ///   - root: The bottom stack's coordinator; a new one by default.
    public init(tab: D, root: Coordinator<D> = Coordinator<D>()) {
        self.root = root
        self.firstTab = tab
        self.tabs = TabNavigation(selection: tab)
    }

    // MARK: - Stacks

    public var selection: D { tabs.selection }

    /// The stack of a tab or sidebar section, created the first time it is asked for.
    public func coordinator(for tab: D) -> Coordinator<D> {
        if let stack = stacks[tab] { return stack }

        let stack = Coordinator<D>()
        stack.onChange = { [weak self] in self?.screensChanged() }
        stacks[tab] = stack
        return stack
    }

    public func `switch`(to tab: D) {
        tabs.switch(to: tab)
    }

    /// Nothing pushed and nothing presented on the tab's stack (a stack never asked for is at its root).
    public func isAtRoot(_ tab: D) -> Bool {
        guard let stack = stacks[tab] else { return true }

        return stack.pathCount == 0 && stack.sheetDestination == nil && stack.fullCoverDestination == nil
    }

    public func popToRoot(_ tab: D) {
        stacks[tab]?.popToRoot()
    }

    /// Every tab stack goes, the first tab is selected again and a held link is dropped: the session ended, and the
    /// next one starts clean. The bottom stack is left alone (it is what shows after a logout).
    public func reset() {
        stacks.removeAll()
        unsavedForms.removeAll()
        hold(nil, forForm: false)
        tabs.switch(to: firstTab)
    }

    // MARK: - Opening

    /// Shows `destination` from anywhere. A route without a tab goes on the bottom stack, or on the selected tab's
    /// stack when it `opensOnSelectedTab`. A tab's route is selected and its stack goes to the route: the tab itself pops to its root, the screen already on top stays, a route
    /// that `replacesStack` replaces the stack, anything else is shown the way it says (`presentation`: pushed, or as a
    /// sheet or cover, as the app shows it). A sheet or cover open on that stack, or on the tab in sight, is closed first, and after that or after a tab
    /// switch the new route waits for the next turn, so the two changes don't land in one frame (the push was lost). A route without a tab goes on the bottom
    /// stack, also the way it says.
    ///
    /// While links are held (`holdLinks(until:)`), a tab's route waits in `heldLink` and opens when they may; the bottom
    /// stack is what shows meanwhile, so its routes open at once. It waits there too when it would close a form that said it has
    /// something typed (`holdsLinks(while:)`), and opens when the form closes, saved or not.
    public func open(_ destination: D) {
        guard let tab = tab(for: destination) else {
            root.navigate(to: destination)
            return
        }

        if let isReady, !isReady() {
            hold(destination, forForm: false)
            return
        }

        if closesUnsavedForm(destination, on: tab) {
            hold(destination, forForm: true)
            return
        }

        // The person went after this one: the older, once the form closes, would take them away from it.
        if waitsForForm {
            hold(nil, forForm: false)
        }

        let stack = coordinator(for: tab)
        let switchesTab = tabs.selection != tab

        // Also over the tab being left: what is over it covers them all, and would hide the one that comes up.
        let covered = [coordinator(for: tabs.selection), stack]
        let hadModal = covered.contains { $0.sheetDestination != nil || $0.fullCoverDestination != nil }

        for tabStack in covered {
            tabStack.dismissSheet()
            tabStack.dismissFullCover()
        }

        tabs.switch(to: tab)

        let land: @MainActor () -> Void = {
            if destination == tab {
                stack.popToRoot()
            } else if destination.presentation != .push {
                stack.navigate(to: destination)
            } else if stack.currentDestination == destination {
                return
            } else if destination.replacesStack {
                stack.replaceAll(with: destination)
            } else {
                stack.navigate(to: destination)
            }
        }

        if hadModal || switchesTab {
            Task { @MainActor in land() }
        } else {
            land()
        }
    }

    /// Whose stack a route goes on; nil is the bottom one.
    private func tab(for destination: D) -> D? {
        destination.tab ?? (destination.opensOnSelectedTab ? tabs.selection : nil)
    }

    // MARK: - Holding links

    private func hold(_ destination: D?, forForm: Bool) {
        heldLink = destination
        waitsForForm = forForm
    }

    /// Holds tab routes until `isReady` (the session is restored, no update screen is up). The condition is watched:
    /// when anything observable it reads changes, a held route opens if it now may. Without it, routes open at once.
    public func holdLinks(until isReady: @escaping @MainActor () -> Bool) {
        self.isReady = isReady
        watchReadiness()
    }

    /// Drops the held route: the session it was meant for ended, and it must not open on the next account.
    public func discardHeldLink() {
        hold(nil, forForm: false)
    }

    // MARK: - Forms

    /// The form `id` has something typed. Where it is, is what is in sight: the cover or the sheet of the selected tab, else the screen on
    /// top of its stack. At the root of the tab there is nothing to hold for: no link takes that screen away.
    ///
    /// It holds until `releaseLinks(ofForm:)` or until that screen closes, in any way. So one that goes without a word, swiped down with its
    /// sheet, never leaves the links waiting for ever.
    func holdLinks(forForm id: UUID) {
        unsavedForms[id] = OpenScreen(inSightOn: tabs.selection, coordinator(for: tabs.selection))
    }

    func releaseLinks(ofForm id: UUID) {
        guard unsavedForms.removeValue(forKey: id) != nil, waitsForForm else { return }

        openHeldLink()
    }

    /// Whether showing `destination` would take away a form with something typed. What is over a stack closes for any route that goes to it,
    /// and covers the other tabs; a screen on the stack goes only when the stack starts over.
    private func closesUnsavedForm(_ destination: D, on tab: D) -> Bool {
        unsavedForms.values.contains { screen in
            guard let stack = stacks[screen.tab], screen.isOpen(on: stack) else { return false }

            return screen.isModal
                ? screen.tab == tab || screen.tab == tabs.selection
                : screen.tab == tab && startsStackOver(destination, on: tab)
        }
    }

    private func startsStackOver(_ destination: D, on tab: D) -> Bool {
        if destination == tab { return true }

        return destination.replacesStack && destination.presentation == .push && coordinator(for: tab).currentDestination != destination
    }

    /// On the next turn: what closed is still leaving the screen, and two changes in one frame lose the second.
    private func screensChanged() {
        unsavedForms = unsavedForms.filter { _, screen in stacks[screen.tab].map(screen.isOpen) ?? false }
        guard waitsForForm else { return }

        Task { @MainActor in openHeldLink() }
    }

    /// `open(_:)` holds it again when a form is in the way.
    private func openHeldLink() {
        guard let held = heldLink, isReady?() ?? true else { return }

        hold(nil, forForm: false)
        open(held)
    }

    private func watchReadiness() {
        guard let isReady else { return }

        withObservationTracking {
            _ = isReady()
        } onChange: { [weak self] in
            Task { @MainActor in self?.readinessChanged() }
        }
    }

    private func readinessChanged() {
        openHeldLink()
        watchReadiness()
    }
}

extension Navigator where D: DeepLinkDestination {

    /// Opens the route a URL names (see `open(_ destination:)`). False when the URL is no route of the app (the app
    /// may still handle it: a web page, a tool), and nothing changes.
    @discardableResult
    public func open(_ url: URL) -> Bool {
        guard let destination = D(url: url) else { return false }

        open(destination)
        return true
    }
}

// MARK: - OpenScreen

/// A screen of a tab, other than its root, to know later whether it is still open.
private struct OpenScreen<D: NavigableDestination> {
    private enum Place {
        case cover(D), sheet(D), pushed(UUID)
    }

    let tab: D
    private let place: Place

    /// What the person sees on that tab; nil at its root.
    @MainActor
    init?(inSightOn tab: D, _ stack: Coordinator<D>) {
        if let cover = stack.fullCoverDestination {
            place = .cover(cover)
        } else if let sheet = stack.sheetDestination {
            place = .sheet(sheet)
        } else if let top = stack.path.last {
            place = .pushed(top.id)
        } else {
            return nil
        }

        self.tab = tab
    }

    /// Over the stack, where it covers the tabs too.
    var isModal: Bool {
        if case .pushed = place { false } else { true }
    }

    @MainActor
    func isOpen(on stack: Coordinator<D>) -> Bool {
        switch place {
        case .cover(let destination): stack.fullCoverDestination == destination
        case .sheet(let destination): stack.sheetDestination == destination
        case .pushed(let id): stack.path.contains { $0.id == id }
        }
    }
}
