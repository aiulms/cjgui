// Windows consumer-only scalar clock. The shared observation records relative
// elapsed time only; QueryPerformanceCounter semantics are supplied by the
// standard monotonic clock instead of dragging the macOS mach FFI into a
// Windows build.
package __CJGUI_APP_NAME__
import std.time.*

class RuleSetOwnerWriteClock {
    private let enabled: Bool
    private let start: MonoTime
    init(enabled: Bool) {
        this.enabled = enabled
        this.start = MonoTime.now()
    }
    func micros(): Int64 {
        if (!enabled) { return -1 }
        return (MonoTime.now() - start).toMicroseconds()
    }
}
