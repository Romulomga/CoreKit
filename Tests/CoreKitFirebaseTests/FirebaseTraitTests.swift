import Testing

/// Without the trait the tests of this part are not even compiled, and a run without them would still be green.
struct FirebaseTraitTests {
    @Test func theSuiteRunsWithTheTraitOn() {
        #if !Firebase
        Issue.record("Run the suite with COREKIT_ALL_TRAITS=1, as the README says: the tests of Firebase are missing here.")
        #endif
    }
}
