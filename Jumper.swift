// Decides how to get you there: back to the open tab, a new tab in the right window, or a fresh start.
import Foundation
import CoreGraphics

struct ChromeWindow: Equatable {
    var id: String
    var name = ""
    var frame = CGRect.zero
    var active = 1                  // counts from 1, as Chrome does
    var tabs: [String] = []         // addresses
    var titles: [String] = []
    var privateMode = false
}

enum Owner: Equatable { case profile(String), someoneElse, unknown }

/// Everything the logic needs from Chrome, so it can be tested without Chrome.
protocol ChromeControl: AnyObject {
    var running: Bool { get }
    func windows() throws -> [ChromeWindow]                             // front to back
    func owners(_ windows: [ChromeWindow], for profile: String) -> [String: Owner]
    func currentProfile() -> Owner                                      // whose window is in front
    func choose(_ profile: String) -> Bool                              // Chrome's own Profiles menu
    func raise(_ window: String) throws
    func select(_ tab: Int, in window: String) throws
    func open(_ address: String, in window: String) throws
    func replace(_ tab: Int, in window: String, with address: String) throws
    func start(_ profile: String?, _ address: String)
    func wait(_ seconds: Double)
}

enum Landing: String { case back, newTab, newWindow, started }

struct Jumper {
    let chrome: ChromeControl

    func go(to b: JumpButton) throws -> Landing {
        guard chrome.running else { chrome.start(b.profile, b.target); return .started }
        guard let me = b.profile else { return try anywhere(b) }

        var ws = try chrome.windows().filter { !$0.privateMode }
        var owners = chrome.owners(ws, for: me)
        func mine(_ w: ChromeWindow) -> Bool { owners[w.id] == .profile(me) }

        // 1. Already open in the right profile: go back to it.
        if let (w, t) = find(b, in: ws.filter(mine)) { try land(w, t); return .back }

        // 2. The right window is open: add a tab there.
        let doubtful = ws.filter { owners[$0.id] == nil || owners[$0.id] == .unknown }
        if find(b, in: doubtful) == nil, let w = ws.first(where: mine) {
            try chrome.raise(w.id); try chrome.open(b.target, in: w.id); return .newTab
        }

        // 3. Ask Chrome itself to bring the profile forward. It opens a window if there isn't one.
        let before = Set(ws.map(\.id))
        guard chrome.choose(me) else {
            // The menu couldn't be used, so hand the address over; Chrome sorts out the window.
            chrome.start(me, b.target); return .newTab
        }
        guard let front = try arrive(me, before) else { chrome.start(me, b.target); return .newTab }
        ws = try chrome.windows().filter { !$0.privateMode }
        owners = chrome.owners(ws, for: me)
        owners[front] = .profile(me)
        if let (w, t) = find(b, in: ws.filter(mine)) { try land(w, t); return .back }

        // The tab is in a window whose owner is still unclear: look at each, and let Chrome say whose it is.
        for w in ws.filter({ (owners[$0.id] ?? .unknown) == .unknown }).prefix(4) {
            guard let t = tab(b, in: w) else { continue }
            try chrome.raise(w.id)
            chrome.wait(0.25)
            if chrome.currentProfile() == .profile(me) { try land(w, t); return .back }
        }

        guard let w = ws.first(where: { $0.id == front }) else { chrome.start(me, b.target); return .newTab }
        let fresh = !before.contains(front)
        try chrome.raise(front)
        if w.tabs.indices.contains(w.active - 1), Self.blank(w.tabs[w.active - 1]) {
            try chrome.replace(w.active, in: front, with: b.target)
        } else {
            try chrome.open(b.target, in: front)
        }
        return fresh ? .newWindow : .newTab
    }

    /// A button with no profile uses whichever window has it, or the one in front.
    private func anywhere(_ b: JumpButton) throws -> Landing {
        let ws = try chrome.windows().filter { !$0.privateMode }
        if let (w, t) = find(b, in: ws) { try land(w, t); return .back }
        guard let w = ws.first else { chrome.start(nil, b.target); return .newWindow }
        try chrome.raise(w.id); try chrome.open(b.target, in: w.id)
        return .newTab
    }

    /// Waits for the profile's window to be in front. A new window also gets a moment to bring back its old tabs.
    private func arrive(_ me: String, _ before: Set<String>) throws -> String? {
        var steady = 0, last: ChromeWindow?
        for step in 0..<60 {
            chrome.wait(0.1)
            guard let front = try chrome.windows().first(where: { !$0.privateMode }) else { continue }
            let now = chrome.currentProfile()
            if case .profile(let p) = now, p != me { continue }
            if now == .someoneElse { continue }
            if now == .unknown, before.contains(front.id), step < 8 { continue }     // give it time to change
            if before.contains(front.id) { return front.id }
            steady = front == last ? steady + 1 : 0
            last = front
            if steady >= 3 { return front.id }
        }
        return nil
    }

    private func land(_ w: ChromeWindow, _ t: Int) throws {
        if w.active != t { try chrome.select(t, in: w.id) }
        try chrome.raise(w.id)
    }
    private func tab(_ b: JumpButton, in w: ChromeWindow) -> Int? {
        if w.tabs.indices.contains(w.active - 1), b.matches(w.tabs[w.active - 1]) { return w.active }
        return w.tabs.firstIndex(where: b.matches).map { $0 + 1 }
    }
    private func find(_ b: JumpButton, in ws: [ChromeWindow]) -> (ChromeWindow, Int)? {
        for w in ws { if let t = tab(b, in: w) { return (w, t) } }
        return nil
    }
    static func blank(_ address: String) -> Bool {
        address.isEmpty || address == "about:blank" || address.hasPrefix("chrome://newtab") || address.hasPrefix("chrome://new-tab-page")
    }
}
