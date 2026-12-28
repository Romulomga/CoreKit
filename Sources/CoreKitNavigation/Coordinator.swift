import Observation
import SwiftUI

// MARK: - NavigationType

/// How `Coordinator.navigate(to:type:)` shows a destination.
public enum NavigationType: Sendable {
    case push, sheet, fullScreenCover
}

// MARK: - Coordinator

/// The navigation state of one `NavigationHost`: the pushed path plus the sheet and
/// full-screen-cover slots. A tab app keeps one per tab, owned above the `TabView`, so a deep
/// link can switch tabs and drive the right stack.
///
/// Screens read it with `@Environment(Coordinator<Route>.self)`; an app whose features only
/// report intent through callbacks drives it from the place that builds the views.
@MainActor
@Observable
public final class Coordinator<D: NavigableDestination> {

    // MARK: - State

    // A result handler lives while its screen is open: each slot drops the ones whose screen just closed.
    var path: [NavigationStep<D>] = [] {
        didSet { screensChanged() }
    }

    public internal(set) var sheetDestination: D? {
        didSet { screensChanged() }
    }

    public internal(set) var fullCoverDestination: D? {
        didSet { screensChanged() }
    }

    /// Offered every push (and every destination of `replaceAll`) before it lands on this stack.
    /// A container that shows some destinations elsewhere returns true to take one, and nothing
    /// is pushed: an iPad list/detail split puts the item beside its list, deep links included.
    @ObservationIgnored public var pushInterceptor: (@MainActor (D) -> Bool)?

    /// Told each time a screen opens or closes here: a link the `Navigator` holds may be waiting for one of them to close.
    @ObservationIgnored var onChange: (@MainActor () -> Void)?

    /// Who receives what a destination hands back with `finish(with:)`, by the destination it was opened as.
    @ObservationIgnored private var resultHandlers: [D: @MainActor (Any) -> Bool] = [:]

    /// The coordinator that opened this one's host as a sheet or a cover, and the destination it opened: a screen in
    /// that host finishes through it.
    @ObservationIgnored private weak var opener: Coordinator<D>?

    @ObservationIgnored private var presentedDestination: D?

    public init() {}

    /// The coordinator of a sheet's or a cover's own host, so `finish(with:)` reaches the screen that opened it.
    init(presentedBy opener: Coordinator<D>, as destination: D) {
        self.opener = opener
        self.presentedDestination = destination
    }

    // MARK: - Reading

    public var pathCount: Int { path.count }

    public var currentDestination: D? { path.last?.destination }

    /// Everything pushed, bottom to top.
    public var destinations: [D] { path.map(\.destination) }

    public func contains(_ destination: D) -> Bool {
        path.contains { $0.destination == destination }
    }

    /// What the user is looking at, modals first.
    func visibleDestination(root: D) -> D {
        fullCoverDestination ?? sheetDestination ?? path.last?.destination ?? root
    }

    // MARK: - Navigating

    /// Shows `destination`. Pushing the destination already on top does nothing: a second tap
    /// that landed before the first push ended stacked the screen twice (two backs to leave it,
    /// two loads). The same route further down the stack is still pushed (profile A → post →
    /// profile A). Twin of CoreKit-Android's `Navigator.navigate`.
    ///
    /// The modal slots need no such check: an equal value is no change to `@Observable` nor to
    /// `.sheet(item:)`, so the sheet already up stays as it is. A different one replaces it, which
    /// is how a deep link shows something over an open sheet.
    ///
    /// Without a `type`, the destination's own `presentation` (push unless it says otherwise).
    public func navigate(to destination: D, type: NavigationType? = nil) {
        show(destination, type: type)
    }

    /// Shows `destination` like `navigate(to:type:)`, and hands `onResult` what it delivers with `finish(with:)`: a
    /// picker that returns the chosen client to the form. A route is a value and can't carry the closure, so the
    /// coordinator keeps it, tied to that destination. Closing it without finishing (a sheet swiped away, back) calls
    /// nothing, and the handler is dropped.
    public func navigate<R>(
        to destination: D,
        type: NavigationType? = nil,
        onResult: @escaping @MainActor (R) -> Void
    ) {
        resultHandlers[destination] = { value in
            guard let result = value as? R else { return false }

            onResult(result)

            return true
        }

        show(destination, type: type)

        // A push the interceptor took (or that never landed) leaves nothing on this stack to finish from.
        forgetClosedHandlers()
    }

    /// Hands `result` to whoever opened the screen on top with `onResult`, then closes it: the cover or the sheet, else
    /// the pushed screen; from inside a sheet's own host, the sheet. Runs once (a double tap delivers once). Without a
    /// handler, or with a value of another type, nothing happens and the screen stays.
    public func finish<R>(with result: R) {
        if let cover = fullCoverDestination, let handler = resultHandlers[cover] {
            deliver(result, to: handler, of: cover) { self.fullCoverDestination = nil }
        } else if let sheet = sheetDestination, let handler = resultHandlers[sheet] {
            deliver(result, to: handler, of: sheet) { self.sheetDestination = nil }
        } else if let top = path.last?.destination, let handler = resultHandlers[top] {
            deliver(result, to: handler, of: top) { self.path.removeLast() }
        } else if let opener, let presentedDestination {
            opener.finishPresented(presentedDestination, with: result)
        }
    }

    private func finishPresented<R>(_ destination: D, with result: R) {
        guard let handler = resultHandlers[destination] else { return }

        if fullCoverDestination == destination {
            deliver(result, to: handler, of: destination) { self.fullCoverDestination = nil }
        } else if sheetDestination == destination {
            deliver(result, to: handler, of: destination) { self.sheetDestination = nil }
        }
    }

    private func deliver<R>(_ result: R, to handler: @MainActor (Any) -> Bool, of destination: D, close: () -> Void) {
        guard handler(result) else { return }

        close()
    }

    private func screensChanged() {
        forgetClosedHandlers()
        onChange?()
    }

    /// A handler lives while its destination is on screen; one closed in any way (swiped away, popped by back, a stack
    /// replaced by a deep link) is dropped as it closes, so the same route back later never reaches the old caller.
    private func forgetClosedHandlers() {
        let open = Set([sheetDestination, fullCoverDestination].compactMap { $0 } + path.map(\.destination))

        resultHandlers = resultHandlers.filter { open.contains($0.key) }
    }

    private func show(_ destination: D, type: NavigationType?) {
        switch type ?? destination.presentation {
        case .push:
            push(NavigationStep(destination: destination))

        case .sheet:
            sheetDestination = destination

        case .fullScreenCover:
            fullCoverDestination = destination
        }
    }

    private func push(_ step: NavigationStep<D>) {
        if pushInterceptor?(step.destination) == true { return }

        guard path.last?.destination != step.destination else { return }

        path.append(step)
    }

    /// What the stack's own controls ask for: a `RouteLink` appends one entry, the back button and
    /// the edge swipe drop entries. An append goes through the same rules as `navigate(to:)`, so a
    /// link tapped twice doesn't stack its screen twice; anything else is the system popping, and
    /// is taken as it is.
    func applyStackChange(_ newPath: [NavigationStep<D>]) {
        if newPath.count == path.count + 1, Array(newPath.dropLast()) == path, let appended = newPath.last {
            push(appended)
        } else {
            path = newPath
        }
    }

    public func pop() {
        guard !path.isEmpty else { return }

        path.removeLast()
    }

    public func popToRoot() {
        path.removeAll()
    }

    /// Pops everything above the first `destination` in the stack; nothing when it isn't there.
    public func pop(to destination: D) {
        guard let index = path.firstIndex(where: { $0.destination == destination }) else { return }

        path.removeSubrange((index + 1)..<path.count)
    }

    public func dismissSheet() {
        sheetDestination = nil
    }

    public func dismissFullCover() {
        fullCoverDestination = nil
    }

    /// Replaces the stack with `destination` over the root: back from the new screen lands on the
    /// root, not on the flow that led to it (the form that issued a document).
    public func replaceAll(with destination: D) {
        replaceAll(with: [destination])
    }

    /// Replaces the stack with `destinations`, bottom to top (a deep link that opens a screen
    /// two levels down). Each one is offered to `pushInterceptor` first, and a claimed one stays
    /// out of the stack.
    public func replaceAll(with destinations: [D]) {
        path = destinations
            .filter { pushInterceptor?($0) != true }
            .map { NavigationStep(destination: $0) }
    }
}
