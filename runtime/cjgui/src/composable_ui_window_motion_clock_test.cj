package cjgui

import std.time.*
import std.unittest.*
import std.unittest.testmacro.*

private class MotionTickReceiver {
    let clock: CjguiWindowAnimationClock
    var calls: Int64 = 0
    var nestedTickStopped = false
    var failOnce = false

    init(clock: CjguiWindowAnimationClock) { this.clock = clock }

    func onTick(time: Float64): Unit {
        calls += 1
        nestedTickStopped = match (clock.advance(time)) {
            case CjguiWindowAnimationAdvance.Stopped(_) => true
            case CjguiWindowAnimationAdvance.Advanced(_) => false
        }
        if (failOnce) {
            failOnce = false
            throw Exception("motion tick test")
        }
    }
}

@Test
func motionTickReadsThePostPaintHandlerAndReleasesItsReentryGuardWithoutWindow(): Unit {
    let lifetime = CjguiWindowNativeLifetime()
    let driver = CjguiComposableUiAnimationDriver(8)
    let clock = CjguiWindowAnimationClock(MonoTime.now(), lifetime, driver, CjguiWindowInteractionPaint())
    let first = MotionTickReceiver(clock)
    let replacement = MotionTickReceiver(clock)
    lifetime.publishCreated(8u64)
    let spec = CjguiComposableUiAnimationSpec.tween(durationMs: 100, easing: CjguiComposableUiAnimationEasing.LINEAR)
    let _ = driver.animateOpacity("semantic:frame", 12, 0.0, spec: spec, nowMs: 0.0)
    clock.setMotionTickHandler(Some(first.onTick))
    let sample = match (clock.advance(10.0)) {
        case CjguiWindowAnimationAdvance.Advanced(value) => value
        case _ => CjguiWindowAnimationSample(false, false, false)
    }
    @Assert(sample.hadActive, true)
    clock.setMotionTickHandler(Some(replacement.onTick))
    replacement.failOnce = true
    var failed = false
    try {
        let _ = clock.finishTick(10.0, sample)
    } catch (error: Exception) { failed = true }
    @Assert(failed, true)
    @Assert(first.calls, 0)
    @Assert(replacement.calls, 1)
    @Assert(replacement.nestedTickStopped, true)
    @Assert(clock.dispatching, false)
    let _ = driver.setReduceMotion(true)
    let _ = clock.finishTick(10.0, sample)
    @Assert(replacement.calls, 1)
}
