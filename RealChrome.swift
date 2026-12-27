// Talks to the real Chrome: its scripting for tabs, and its Profiles menu for whose window is whose.
import Cocoa
import ApplicationServices
import os

let journal = Logger(subsystem: "com.local.jump", category: "jump")     // outcomes and counts, never names or addresses

enum Permission {
    static var switching: Bool { AXIsProcessTrusted() }
    static func askSwitching() {
        _ = AXIsProcessTrustedWithOptions([kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary)
    }
    /// True, false, or nil if it hasn't been decided. With `ask`, macOS shows its question and this waits for the answer.
    static func tabs(ask: Bool) -> Bool? {
        let to = NSAppleEventDescriptor(bundleIdentifier: RealChrome.id)
        guard let d = to.aeDesc else { return nil }
        switch AEDeterminePermissionToAutomateTarget(d, typeWildCard, typeWildCard, ask) {
        case noErr: return true
        case OSStatus(errAEEventNotPermitted): return false
        default: return nil
        }
    }
}

final class RealChrome: ChromeControl {
    static let id = "com.google.Chrome"
    static let app = URL(fileURLWithPath: "/Applications/Google Chrome.app")
    let profiles: [Profile]
    private var menu: (pid: pid_t, list: AXUIElement)?

    init() {
        let d = try? Data(contentsOf: Shelf.folder.appendingPathComponent("profiles.json"))
        profiles = d.flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } ?? []
    }

    static var process: NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated } }
    var running: Bool { Self.process != nil }
    func wait(_ s: Double) { Thread.sleep(forTimeInterval: s) }

    // MARK: tabs

    struct Trouble: LocalizedError { var errorDescription: String? }

    @discardableResult
    private func tell(_ script: String) throws -> NSAppleEventDescriptor {
        var e: NSDictionary?
        let r = NSAppleScript(source: "with timeout of 5 seconds\ntell application id \"\(Self.id)\"\n\(script)\nend tell\nend timeout")?.executeAndReturnError(&e)
        guard let r, e == nil else {
            let n = e?[NSAppleScript.errorNumber] as? Int ?? 0
            journal.error("Chrome answered with error \(n)")
            throw Trouble(errorDescription: "Chrome didn't answer (\(n)).")
        }
        return r
    }
    private func q(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    func windows() throws -> [ChromeWindow] {
        for attempt in 0..<4 {
            do {
                let r = try tell("""
                if (count of windows) is 0 then return {}
                return {id of windows, name of windows, active tab index of windows, mode of windows, URL of tabs of windows, title of tabs of windows, bounds of windows}
                """)
                if let ws = Self.read(r) { return ws }
            } catch { if attempt == 3 { throw error } }
            wait(0.08)      // something opened or closed while we were asking
        }
        throw Trouble(errorDescription: "Chrome's windows kept changing.")
    }

    static func read(_ r: NSAppleEventDescriptor) -> [ChromeWindow]? {
        func list(_ d: NSAppleEventDescriptor?) -> [NSAppleEventDescriptor] {
            guard let d, d.numberOfItems > 0 else { return [] }
            return (1...d.numberOfItems).compactMap { d.atIndex($0) }
        }
        let c = list(r)
        guard !c.isEmpty else { return [] }
        guard c.count == 7 else { return nil }
        let cols = c.map(list), n = cols[0].count
        guard cols.allSatisfy({ $0.count == n }) else { return nil }
        return (0..<n).map { i in
            var f = CGRect.zero
            let b = cols[6][i]
            if b.numberOfItems == 4 {
                let v = list(b).map { CGFloat($0.int32Value) }
                f = CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1])
            } else if b.data.count == 8 {       // the old rectangle type: top, left, bottom, right
                let v = b.data.withUnsafeBytes { p in (0..<4).map { CGFloat(p.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) } }
                f = CGRect(x: v[1], y: v[0], width: v[3] - v[1], height: v[2] - v[0])
            }
            return ChromeWindow(id: cols[0][i].stringValue ?? "", name: cols[1][i].stringValue ?? "", frame: f, active: Int(cols[2][i].int32Value),
                                tabs: list(cols[4][i]).map { $0.stringValue ?? "" }, titles: list(cols[5][i]).map { $0.stringValue ?? "" },
                                privateMode: cols[3][i].stringValue == "incognito")
        }
    }

    func raise(_ w: String) throws {
        try tell("""
        try
        if minimized of window id \(q(w)) then set minimized of window id \(q(w)) to false
        end try
        set index of window id \(q(w)) to 1
        activate
        """)
        if let p = Self.process { AXUIElementSetAttributeValue(AXUIElementCreateApplication(p.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }
    }
    func select(_ t: Int, in w: String) throws { try tell("set active tab index of window id \(q(w)) to \(t)") }
    func open(_ a: String, in w: String) throws { try tell("make new tab at end of tabs of window id \(q(w)) with properties {URL:\(q(a))}") }
    func replace(_ t: Int, in w: String, with a: String) throws { try tell("set URL of tab \(t) of window id \(q(w)) to \(q(a))") }

    func start(_ profile: String?, _ address: String) {
        guard let u = URL(string: address) else { return }
        let c = NSWorkspace.OpenConfiguration()
        guard let profile else { NSWorkspace.shared.open([u], withApplicationAt: Self.app, configuration: c); return }
        c.arguments = ["--profile-directory=\(profile)", address]
        c.createsNewApplicationInstance = running       // hands over to the running Chrome and quits
        NSWorkspace.shared.openApplication(at: Self.app, configuration: c) { _, e in if e != nil { journal.error("Chrome didn't start") } }
    }

    // MARK: whose window

    /// Chrome's accessible window titles end with the profile when there's more than one: "Page - Google Chrome - Name".
    func owners(_ ws: [ChromeWindow], for profile: String) -> [String: Owner] {
        guard Permission.switching, let p = Self.process, let want = profiles.first(where: { $0.folder == profile }) else { return [:] }
        let app = AXUIElementCreateApplication(p.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 1)
        let list: [AXUIElement] = value(app, kAXWindowsAttribute) ?? []
        var seen: [(title: String, frame: CGRect)] = list.map { (value($0, kAXTitleAttribute) ?? "", frame($0)) }
        var out: [String: Owner] = [:]
        for w in ws {
            guard let i = seen.firstIndex(where: { Self.same($0.title, $0.frame, w) }) else { continue }
            out[w.id] = Self.owner(seen[i].title, want, profiles)
            seen.remove(at: i)
        }
        return out
    }
    static func same(_ title: String, _ f: CGRect, _ w: ChromeWindow) -> Bool {
        guard w.name.isEmpty || title.hasPrefix(w.name) else { return false }
        return w.frame == .zero || (abs(f.minX - w.frame.minX) < 3 && abs(f.minY - w.frame.minY) < 3 && abs(f.width - w.frame.width) < 3)
    }
    static func owner(_ title: String, _ want: Profile, _ all: [Profile]) -> Owner {
        guard let r = title.range(of: "Google Chrome", options: .backwards) else { return .unknown }
        let tail = title[r.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: " -–—"))
        guard !tail.isEmpty else { return .unknown }
        let could = all.filter { $0.menuTitles.contains(tail) }
        if could.isEmpty { return .unknown }
        if !could.contains(want) { return .someoneElse }
        return could.count == 1 ? .profile(want.folder) : .unknown
    }

    // MARK: Chrome's Profiles menu

    private func items() -> (items: [AXUIElement], titles: [String]) {
        guard Permission.switching, let p = Self.process else { return ([], []) }
        let known = Set(profiles.flatMap(\.menuTitles))
        func run(_ list: AXUIElement) -> ([AXUIElement], [String]) {
            let all = children(list), names = all.map { value($0, kAXTitleAttribute) ?? "" }
            var best = 0..<0, start = 0
            for i in 0...names.count where i == names.count || !known.contains(names[i]) {
                if i - start > best.count { best = start..<i }
                start = i + 1
            }
            return (Array(all[best]), Array(names[best]))
        }
        if let m = menu, m.pid == p.processIdentifier { let r = run(m.list); if !r.0.isEmpty { return r } }
        let app = AXUIElementCreateApplication(p.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 2)
        guard let bar: AXUIElement = value(app, kAXMenuBarAttribute) else { return ([], []) }
        var best: ([AXUIElement], [String]) = ([], [])
        for m in children(bar).dropFirst() {
            guard let list = children(m).first else { continue }
            let r = run(list)
            if r.0.count > best.0.count { best = r; menu = (p.processIdentifier, list) }
            if best.0.count >= profiles.count { break }
        }
        return best
    }

    func currentProfile() -> Owner {
        let m = items(), at = Self.assign(m.titles, profiles)
        guard let i = m.items.firstIndex(where: { !((value($0, kAXMenuItemMarkCharAttribute) as String?) ?? "").isEmpty }) else { return .unknown }
        return at.first { $0.value == i }.map { .profile($0.key) } ?? .unknown
    }

    func choose(_ profile: String) -> Bool {
        let m = items()
        guard let i = Self.assign(m.titles, profiles)[profile] else {
            journal.error("profile not found in Chrome's menu (\(m.titles.count) of \(self.profiles.count) listed)")
            return false
        }
        guard AXUIElementPerformAction(m.items[i], kAXPressAction as CFString) == .success else { return false }
        if let p = Self.process { AXUIElementSetAttributeValue(AXUIElementCreateApplication(p.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue) }
        return true
    }

    /// Which menu item is which profile, by order where possible and by elimination otherwise. Never guesses.
    static func assign(_ titles: [String], _ all: [Profile]) -> [String: Int] {
        func whole(_ list: [Profile]) -> [String: Int]? {
            guard list.count == titles.count, zip(list, titles).allSatisfy({ $0.menuTitles.contains($1) }) else { return nil }
            return Dictionary(uniqueKeysWithValues: list.enumerated().map { ($1.folder, $0) })
        }
        if let r = whole(all.filter { $0.order != nil }.sorted { $0.order! < $1.order! }) { return r }
        let byName = all.sorted { let c = $0.name.localizedCompare($1.name); return c == .orderedSame ? $0.folder < $1.folder : c == .orderedAscending }
        if let r = whole(byName) { return r }
        var found: [String: Int] = [:], left = byName, open = Array(titles.indices), moved = true
        while moved {
            moved = false
            for i in open {
                let could = left.filter { $0.menuTitles.contains(titles[i]) }
                if could.count == 1 { found[could[0].folder] = i; left.removeAll { $0 == could[0] }; open.removeAll { $0 == i }; moved = true }
            }
        }
        for t in Set(open.map { titles[$0] }) {
            let places = open.filter { titles[$0] == t }, who = left.filter { $0.menuTitles.contains(t) }
            if places.count == who.count, Set(who.map(\.name)).count == 1 { for (p, i) in zip(who, places) { found[p.folder] = i } }
        }
        return found
    }

    /// For checking on the real Chrome without touching anything.
    func report() {
        guard running, Permission.switching, Permission.tabs(ask: false) == true, let ws = try? windows() else {
            journal.notice("ready: Chrome running \(self.running), switching \(Permission.switching), tabs \(String(describing: Permission.tabs(ask: false)), privacy: .public)")
            return
        }
        let m = items(), mine = profiles.first?.folder ?? "", o = owners(ws, for: mine)
        func n(_ f: (Owner) -> Bool) -> Int { o.values.filter(f).count }
        journal.notice("ready: \(ws.count) windows, menu lists \(m.titles.count) of \(self.profiles.count), matched \(Self.assign(m.titles, self.profiles).count); titles say first profile \(n { $0 == .profile(mine) }), other \(n { $0 == .someoneElse }), unclear \(ws.count - n { $0 != .unknown }); ticked \(String(describing: self.currentProfile()), privacy: .public)")
    }

    private func value<T>(_ e: AXUIElement, _ name: String) -> T? {
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success else { return nil }
        return v as? T
    }
    private func children(_ e: AXUIElement) -> [AXUIElement] { value(e, kAXChildrenAttribute) ?? [] }
    private func frame(_ e: AXUIElement) -> CGRect {
        var r = CGRect.zero
        if let p: AXValue = value(e, kAXPositionAttribute) { AXValueGetValue(p, .cgPoint, &r.origin) }
        if let s: AXValue = value(e, kAXSizeAttribute) { AXValueGetValue(s, .cgSize, &r.size) }
        return r
    }
}
