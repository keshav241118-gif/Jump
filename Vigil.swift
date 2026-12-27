// When a locked page is open to you, and when it shuts again. Plain rules, no windows, so they can be tested.
import Foundation

struct Vigil {
    enum Sight { case attended, shown, gone }       // in front of you, open somewhere else, or not open
    static let arriving = 20.0      // from the fingerprint until the page is up
    static let left = 5.0           // after you change tab or close it
    static let away = 60.0          // while you're in another app or window
    static let idle = 300.0         // nobody touching the Mac

    private(set) var open = false
    private var allowed = Date.distantPast, shown = Date.distantPast, attended = Date.distantPast, arrived = false

    mutating func allow(_ now: Date) { open = true; arrived = false; allowed = now; shown = now; attended = now }
    mutating func shut() { open = false }

    /// Gaps count too: time is checked before this look is written down, so sleeping through it still locks.
    mutating func look(_ s: Sight, idle: Double, now: Date) {
        guard open else { return }
        if arrived {
            if now.timeIntervalSince(shown) > Self.left || now.timeIntervalSince(attended) > Self.away { open = false; return }
        } else if now.timeIntervalSince(allowed) > Self.arriving { open = false; return }
        if idle > Self.idle, now.timeIntervalSince(allowed) > Self.idle { open = false; return }
        if s != .gone { shown = now; if !arrived { arrived = true; attended = now } }
        if s == .attended { attended = now }
    }
}
