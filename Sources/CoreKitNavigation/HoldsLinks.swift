import SwiftUI

extension View {
    /// For a form: while it has something typed and not saved, a link that would close it waits, and opens when the form closes, saved or not
    /// (`Navigator.heldLink`). Without it, `Navigator.open(_:)` closes the sheet or the cover that is open to show the link, and what was
    /// typed goes with it, without a question.
    ///
    /// Only what would take the form away waits: over a form that was pushed, the link opens at once, and the form is one step back. It lives
    /// well with `Navigator.holdLinks(until:)`, which is the app's own reason to wait.
    ///
    /// Goes on any screen shown by a `NavigationTab`, or by a sheet or a cover over one. Outside a `TabNavigationRoot(navigator:)` it does
    /// nothing. Only for iOS: on Android a link opens over the form, which stays in the stack with what was typed.
    public func holdsLinks(while hasUnsavedChanges: Bool) -> some View {
        modifier(HoldsLinks(hasUnsavedChanges: hasUnsavedChanges))
    }
}

private struct HoldsLinks: ViewModifier {
    @Environment(\.linkHolder) private var linkHolder

    /// Tells this form from another.
    @State private var form = UUID()

    let hasUnsavedChanges: Bool

    func body(content: Content) -> some View {
        content
            .onChange(of: hasUnsavedChanges, initial: true) { _, hasUnsavedChanges in
                if hasUnsavedChanges {
                    linkHolder?.holdLinks(forForm: form)
                } else {
                    linkHolder?.releaseLinks(ofForm: form)
                }
            }
    }
}

/// The `Navigator` a form is under, whatever the app's type of route.
@MainActor
protocol LinkHolder: AnyObject {
    func holdLinks(forForm id: UUID)

    func releaseLinks(ofForm id: UUID)
}

extension Navigator: LinkHolder {}

private struct LinkHolderKey: EnvironmentKey {
    static var defaultValue: (any LinkHolder)? { nil }
}

extension EnvironmentValues {
    var linkHolder: (any LinkHolder)? {
        get { self[LinkHolderKey.self] }
        set { self[LinkHolderKey.self] = newValue }
    }
}
