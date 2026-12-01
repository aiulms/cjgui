package cjgui

private class CjguiProxyRecoveryTestCounters {
    var exhausted: Int64 = 0
    var ownerChecks: Int64 = 0
}

@Test
func refusedProxyRecoveryWaitsWithoutSpendingAndFinishesOneBudget(): Unit {
    let recovery = CjguiWindowProxyRecovery()
    let noSource = (-1i64, -1i64, -1i64)
    let noPresentation = (-1i64, -1i64)
    let counters = CjguiProxyRecoveryTestCounters()
    let trace = { _: String => () }
    let recordFailure = { => counters.exhausted += 1 }
    let ownerMissing = { =>
        counters.ownerChecks += 1
        false
    }
    let ownerReady = { => true }

    recovery.schedule(59, 239, CJGUI_COMPOSABLE_UI_TEXT_INPUT, 8u64)
    let _ = recovery.beginAttempt(false, 8u64, None, noSource, noPresentation, false,
        ownerMissing, trace, recordFailure)
    let _ = recovery.beginAttempt(true, 8u64, None, noSource, noPresentation, true,
        ownerMissing, trace, recordFailure)
    @Assert(recovery.isPending(), true)
    @Assert(counters.ownerChecks, 0)
    @Assert(recovery.attemptCount(), 0)

    let missing = recovery.beginAttempt(true, 8u64, None, noSource, noPresentation, false,
        ownerMissing, trace, recordFailure)
    let waitsForRefresh = match (missing) {
        case CjguiWindowProxyRecoveryAttempt.Refresh => true
        case _ => false
    }
    @Assert(waitsForRefresh, true)
    @Assert(counters.ownerChecks, 1)
    @Assert(recovery.attemptCount(), 0)

    for (_ in 0..5) {
        let _ = recovery.beginAttempt(true, 8u64, None, noSource, noPresentation, false,
            ownerReady, trace, recordFailure)
    }
    @Assert(counters.exhausted, 1)
    @Assert(recovery.failureCount(), 1)
    @Assert(recovery.attemptCount(), 4)
    @Assert(recovery.isPending(), true)

    // An identical resource in a new binding cannot consume the old attempt.
    let _ = recovery.beginAttempt(true, 9u64, None, noSource, noPresentation, false,
        ownerReady, trace, recordFailure)
    @Assert(recovery.isPending(), false)

    recovery.schedule(59, 239, CJGUI_COMPOSABLE_UI_TEXT_INPUT, 9u64)
    @Assert(recovery.attemptCount(), 0)
    recovery.retireUnlessFocused(59, 239, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(recovery.isPending(), true)
    recovery.retireUnlessFocused(59, 240, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(recovery.isPending(), false)
}
