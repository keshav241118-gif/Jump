// Makes sure you end up looking at the window, not just that it opened.
// Clicking the wallpaper slides every window off to the edges. macOS only slides them back when a different app
// comes forward, so if Chrome was already the front app its windows would stay parked out of sight.
import Cocoa

enum Stage {
    enum Place: Equatable { case there, aside, behind, missing }

    private static func windows() -> [(pid: pid_t, owner: String, layer: Int, frame: CGRect)] {     // on screen, front to back
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []).map { w in
            let f = (w[kCGWindowBounds as String] as! CFDictionary?).flatMap { CGRect(dictionaryRepresentation: $0) } ?? .zero
            let seen = (w[kCGWindowAlpha as String] as? Double ?? 1) > 0
            return (w[kCGWindowOwnerPID as String] as? pid_t ?? 0, w[kCGWindowOwnerName as String] as? String ?? "", seen ? w[kCGWindowLayer as String] as? Int ?? 0 : -1, f)
        }
    }

    /// While the desktop is showing, the window manager keeps a cover just under the Dock.
    static var desktopShown: Bool { windows().contains { $0.owner == "WindowManager" && $0.layer == 18 } }

    private static let toggle: (@convention(c) (CFString, Int32) -> Int32)? =
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CoreDockSendNotification").map { unsafeBitCast($0, to: (@convention(c) (CFString, Int32) -> Int32).self) }

    /// Slides the windows back if they're aside. Call before bringing anything forward: this is a toggle, and
    /// macOS may be about to slide them back by itself once another app is in front.
    @discardableResult static func uncover() -> Bool {
        guard desktopShown, let toggle else { return false }
        _ = toggle("com.apple.showdesktop.awake" as CFString, 0)
        return true
    }

    static func place(_ pid: pid_t, _ frame: CGRect) -> Place {
        let ws = windows().filter { $0.layer == 0 && $0.frame.width > 60 && $0.frame.height > 60 }
        let same = ws.filter { $0.pid == pid && abs($0.frame.width - frame.width) < 3 && abs($0.frame.height - frame.height) < 3 }
        guard !same.isEmpty else { return .missing }
        guard same.contains(where: { abs($0.frame.minX - frame.minX) < 3 && abs($0.frame.minY - frame.minY) < 3 }) else { return .aside }
        return ws.first?.pid == pid && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid ? .there : .behind
    }

    /// Watches until the window is in place and in front, helping where macOS doesn't. Not for the main thread.
    static func arrive(_ pid: pid_t, frame: () -> CGRect?, raise: () -> Void) -> (there: Bool, help: [String]) {
        var help: [String] = [], stuck = 0, last = Place.missing
        for _ in 0..<40 {
            guard let f = frame() else { Thread.sleep(forTimeInterval: 0.1); continue }
            let now = place(pid, f)
            if now == .there { return (true, help) }
            stuck = now == last ? stuck + 1 : 0
            last = now
            if stuck >= 6, help.count < 3 {         // it had its chance to settle
                stuck = 0
                if now == .aside, let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first {
                    finder.activate()               // a different app in front makes macOS slide everything back, and can't slide it away again
                    Thread.sleep(forTimeInterval: 0.12)
                }
                help.append("\(now)")
                raise()
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return (false, help)
    }
}
