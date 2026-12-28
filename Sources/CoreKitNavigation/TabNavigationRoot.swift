import SwiftUI

/// A `TabView` bound to a `TabNavigation`, which it puts in the environment and whose selection it
/// reports to `NavigationDiagnostics`. Each tab is usually a `NavigationHost` with a coordinator
/// of its own, tagged with its root destination.
public struct TabNavigationRoot<D: NavigableDestination, Content: View>: View {

    @State private var tabNavigation: TabNavigation<D>

    /// Put in the environment for the tabs' `NavigationTab`s, when the root was built on one.
    private let navigator: Navigator<D>?

    private let content: () -> Content

    private let animateSelection: Bool

    public init(
        tabNavigation: TabNavigation<D>,
        animateSelection: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.content = content
        self.animateSelection = animateSelection
        self.navigator = nil
        self._tabNavigation = State(initialValue: tabNavigation)
    }

    /// The tabs of a `Navigator`: its selection drives the `TabView`, and the navigator goes in the environment, where
    /// each `NavigationTab` finds its stack.
    public init(
        _ navigator: Navigator<D>,
        animateSelection: Bool = false,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.content = content
        self.animateSelection = animateSelection
        self.navigator = navigator
        self._tabNavigation = State(initialValue: navigator.tabs)
    }

    public var body: some View {
        @Bindable var tabNavigation = tabNavigation

        TabView(selection: $tabNavigation.selection) {
            content()
        }
        .onAppear {
            NavigationDiagnostics.report(route: tabNavigation.selection.routeName)
        }
        .onChange(of: tabNavigation.selection.id) { _, _ in
            NavigationDiagnostics.report(route: tabNavigation.selection.routeName)
        }
        .animation(animateSelection ? .easeInOut(duration: 0.25) : nil, value: tabNavigation.selection)
        .environment(tabNavigation)
        .environment(navigator)
        .environment(\.linkHolder, navigator)
    }
}
