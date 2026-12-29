import Testing

/// Without the trait the tests of this part are not even compiled, and a run without them would still be green.
struct MixpanelTraitTests {
    @Test func theSuiteRunsWithTheTraitOn() {
        #if !Mixpanel
        Issue.record("Run the suite with COREKIT_ALL_TRAITS=1, as the README says: the tests of Mixpanel are missing here.")
        #endif
    }
}
