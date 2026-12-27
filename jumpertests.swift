// Runs the jump logic against a pretend Chrome, in every state it could be in.
import Foundation
import LocalAuthentication
import CoreGraphics

/// The wall: which light belongs to which moment, and never a wrong or missing picture.
func deckChecks(_ tell: (String, Bool, Any) -> Void) {
    func check(_ n: String, _ ok: Bool, _ d: Any = "") { tell(n, ok, d) }
    for p in Deck.widgets + [Deck.panel(8), Deck.panel(9)] {
        let whole = CGRect(origin: .zero, size: p.size), all = 0..<p.keys, n = "\(Int(p.width))×\(Int(p.height))"
        check("\(n): keys and names stay on the body", all.allSatisfy { let c = p.cap($0); return whole.insetBy(dx: 8, dy: 8).contains(c) && c.maxY + p.drop + p.type * 0.7 < p.height - 8 })
        check("\(n): cells cover it all, once", abs(all.reduce(0) { $0 + p.cell($1).width * p.cell($1).height } - p.width * p.height) < 0.5 && all.allSatisfy { i in all.allSatisfy { i == $0 || p.cell(i).intersection(p.cell($0)).width * p.cell(i).intersection(p.cell($0)).height < 0.01 } })
        check("\(n): each key and name sits in its own cell", all.allSatisfy { let c = p.cap($0), r = p.cell($0); return r.contains(c) && r.maxY >= c.maxY + p.drop + p.type / 2 })
    }
    // Measured on this Mac: a medium widget lives in a window 8 points bigger on every side.
    let mine = Spot.Window(id: 7, frame: CGRect(x: 368, y: 46, width: 360, height: 180)), days = Spot.Window(id: 8, frame: CGRect(x: 368, y: 226, width: 360, height: 180))
    let one = Spot.Window(id: 9, frame: CGRect(x: 728, y: 46, width: 180, height: 180)), big = Spot.Window(id: 10, frame: CGRect(x: 100, y: 500, width: 720, height: 360))
    for i in 0..<8 {
        let c = Deck.medium.centre(i), at = CGPoint(x: 376 + c.x, y: 54 + c.y), h = Spot.clicked(i, at: at, in: [days, mine, one, big])
        check("key \(i + 1): found, and the light is centred on it", h?.window == 7 && h.map { abs($0.cap.midX - at.x) < 0.01 && abs($0.cap.midY - at.y) < 0.01 && $0.cap.width == 48 } == true, h as Any)
        let w = Deck.wide.centre(i), far = CGPoint(x: 108 + w.x + 40, y: 508 + w.y + 30), g = Spot.clicked(i, at: far, in: [mine, big])
        check("key \(i + 1), extra large, clicked off centre: still centred", g.map { abs($0.cap.midX - 108 - w.x) < 0.01 && abs($0.cap.midY - 508 - w.y) < 0.01 } == true, g as Any)
    }
    check("another button's key doesn't answer", Spot.clicked(3, at: CGPoint(x: 376 + Deck.medium.centre(0).x, y: 54 + Deck.medium.centre(0).y), in: [mine]) == nil)
    check("a single key holds any button", Spot.clicked(3, at: CGPoint(x: 800, y: 130), in: [mine, one])?.window == 9)
    check("a click elsewhere finds nothing", Spot.clicked(0, at: CGPoint(x: 1500, y: 900), in: [mine, days, one, big]) == nil)
    check("a window that is no widget size isn't one", Spot.widget(in: Spot.Window(id: 1, frame: CGRect(x: 0, y: 0, width: 464, height: 284))) == nil)
}

/// A button tied to one Chrome profile, with several addresses that all count as being there.
let adsButton = JumpButton(
    id: "meta-ads", name: "Meta Ads", glyph: "meta", a: [0, 0.18, 0.95], b: [0.02, 0.42, 1], kind: .web,
    target: "https://adsmanager.facebook.com/adsmanager/manage/campaigns",
    match: ["adsmanager.facebook.com", "business.facebook.com/adsmanager", "facebook.com/adsmanager", "facebook.com/ads/manager"],
    profile: "Profile 2", profileName: "Work")

final class PretendChrome: ChromeControl {
    var running = true, ws: [ChromeWindow] = [], who: [String: String] = [:]
    var titlesTellOwner = true, menuTicks = true, menuWorks = true, slow = 0
    var restored: [String] = ["chrome://newtab/"]
    var log: [String] = [], pending: (Int, () -> Void)?, made = 100, visited: [String] = []
    func windows() throws -> [ChromeWindow] { ws }
    func owners(_ w: [ChromeWindow], for p: String) -> [String: Owner] {
        titlesTellOwner ? Dictionary(uniqueKeysWithValues: w.map { ($0.id, who[$0.id] == p ? .profile(p) : .someoneElse) }) : [:]
    }
    func currentProfile() -> Owner { guard menuTicks, let f = ws.first else { return .unknown }; return .profile(who[f.id]!) }
    func choose(_ p: String) -> Bool {
        guard menuWorks else { return false }
        log.append("menu"); pending = (slow, { [self] in
            if let i = ws.firstIndex(where: { who[$0.id] == p }) { ws.insert(ws.remove(at: i), at: 0) }
            else { made += 1; who["\(made)"] = p; ws.insert(ChromeWindow(id: "\(made)", active: restored.count, tabs: restored), at: 0) } })
        return true
    }
    func raise(_ id: String) throws { let i = ws.firstIndex { $0.id == id }!; ws.insert(ws.remove(at: i), at: 0); visited.append(id) }
    func select(_ t: Int, in id: String) throws { ws[ws.firstIndex { $0.id == id }!].active = t }
    func open(_ a: String, in id: String) throws { let i = ws.firstIndex { $0.id == id }!; ws[i].tabs.append(a); ws[i].active = ws[i].tabs.count; log.append("tab") }
    func replace(_ t: Int, in id: String, with a: String) throws { ws[ws.firstIndex { $0.id == id }!].tabs[t - 1] = a; log.append("replace") }
    func start(_ p: String?, _ a: String) { log.append("start:\(p ?? "-")") }
    func wait(_ s: Double) { if let (n, f) = pending { if n <= 0 { pending = nil; f() } else { pending = (n - 1, f) } } }
    func add(_ id: String, _ p: String, _ tabs: [String], active: Int = 1, hidden: Bool = false) { who[id] = p; ws.append(ChromeWindow(id: id, active: active, tabs: tabs, privateMode: hidden)) }
    var ads: Int { ws.flatMap(\.tabs).filter(adsButton.matches).count }
}

/// Answers like Touch ID would, without touching the real one.
final class PretendFinger: LAContext {
    var ok = false, error: LAError?, waits = false, gone = false, asked: [LAPolicy] = [], reply: ((Bool, Error?) -> Void)?
    override func evaluatePolicy(_ p: LAPolicy, localizedReason: String, reply: @escaping (Bool, Error?) -> Void) {
        asked.append(p); if waits { self.reply = reply } else { reply(ok, error) }
    }
    override func invalidate() { gone = true }
}

@main enum Tests { static func main() {
    var fails = 0
    func check(_ n: String, _ ok: Bool, _ d: @autoclosure () -> Any = "") { print(ok ? "ok    \(n)" : "FAIL  \(n)  \(d())"); if !ok { fails += 1 } }
    let b = adsButton, me = "Profile 2", other = "Default"
    let adsTab = "https://adsmanager.facebook.com/adsmanager/manage/campaigns?act=123&business_id=9", mail = "https://mail.google.com/mail/u/0/#inbox"

    // The same stories must end well however much, or little, Chrome tells us.
    for (how, titles, ticks) in [("full info", true, true), ("menu only", false, true), ("titles only", true, false), ("almost nothing", false, false)] {
        func world(_ build: (PretendChrome) -> Void) -> (PretendChrome, Landing?) {
            let c = PretendChrome(); c.titlesTellOwner = titles; c.menuTicks = ticks; c.slow = 3; build(c)
            return (c, try? Jumper(chrome: c).go(to: b))
        }
        func onAds(_ c: PretendChrome) -> Bool { guard let f = c.ws.first else { return false }; return c.who[f.id] == me && b.matches(f.tabs[f.active - 1]) }

        var (c, r) = world { $0.add("1", other, [mail]); $0.add("2", me, [mail, adsTab, mail], active: 3) }
        check("[\(how)] ads open: goes back, no new tab", r == .back && c.ads == 1 && onAds(c), (r as Any, c.ws))
        (c, r) = world { $0.add("2", me, [adsTab]) }
        check("[\(how)] already looking at it: nothing changes", r == .back && c.ads == 1 && onAds(c), (r as Any, c.ws))
        (c, r) = world { $0.add("1", other, [mail]); $0.add("2", me, [mail]) }
        check("[\(how)] Work open, no ads: one new tab there", r == .newTab && c.ads == 1 && onAds(c) && c.ws.count == 2, (r as Any, c.ws))
        (c, r) = world { $0.add("1", other, [mail]) }
        check("[\(how)] Work closed: opens it with ads, no blank tab", r == .newWindow && c.ads == 1 && onAds(c) && c.ws[0].tabs.count == 1, (r as Any, c.ws))
        (c, r) = world { $0.add("1", other, [mail]); $0.restored = [mail, adsTab] }
        check("[\(how)] closed, but it reopens with ads in it: no duplicate", r == .back && c.ads == 1 && onAds(c), (r as Any, c.ws))
        (c, r) = world { $0.running = false }
        check("[\(how)] Chrome not running: starts it in Work", r == .started && c.log == ["start:\(me)"], c.log)
        if titles || ticks {
            (c, r) = world { $0.add("1", other, [adsTab]); $0.add("2", me, [mail]) }
            check("[\(how)] ads open in another profile: ignores that one", r == .newTab && c.ads == 2 && onAds(c), (r as Any, c.ws))
            (c, r) = world { $0.add("2", me, [mail]); $0.add("3", me, [mail, adsTab]) }
            check("[\(how)] two Work windows, ads in the back one", r == .back && c.ads == 1 && onAds(c), (r as Any, c.ws))
        }
        (c, r) = world { $0.add("9", me, [adsTab], hidden: true); $0.add("2", me, [mail]) }
        check("[\(how)] ignores Incognito", r == .newTab && c.ws.contains { $0.id == "2" && $0.tabs.contains(where: b.matches) }, (r as Any, c.ws))
        (c, r) = world { $0.add("1", other, [mail]); $0.menuWorks = false }
        check("[\(how)] menu unavailable: still gets there", r == .newTab && c.log == ["start:\(me)"], c.log)
        (c, r) = world { $0.add("1", other, [mail]); $0.add("2", me, [mail]); for _ in 0..<1 { _ = try? Jumper(chrome: $0).go(to: b) } }
        check("[\(how)] clicking twice makes one tab", c.ads == 1 && onAds(c), c.ws)
    }
    // Two YouTube buttons, two accounts: each only ever goes to its own.
    let yt = "https://www.youtube.com/", video = "https://www.youtube.com/watch?v=abc&t=9"
    func tube(_ p: String) -> JumpButton { JumpButton(id: p, name: "YouTube", glyph: "youtube", a: [], b: [], kind: .web, target: yt, profile: p) }
    for (how, titles, ticks) in [("full info", true, true), ("menu only", false, true), ("titles only", true, false)] {
        for (mine, theirs) in [(me, other), (other, me)] {
            func world(_ build: (PretendChrome) -> Void) -> (PretendChrome, Landing?) {
                let c = PretendChrome(); c.titlesTellOwner = titles; c.menuTicks = ticks; c.slow = 3; build(c); return (c, try? Jumper(chrome: c).go(to: tube(mine)))
            }
            func there(_ c: PretendChrome) -> Bool { c.who[c.ws[0].id] == mine && tube(mine).matches(c.ws[0].tabs[c.ws[0].active - 1]) }
            func count(_ c: PretendChrome) -> Int { c.ws.flatMap(\.tabs).filter(tube(mine).matches).count }
            var (c, r) = world { $0.add("1", theirs, [mail, video], active: 2); $0.add("2", mine, [adsTab, video, mail]) }
            check("[\(how)] YouTube, \(mine): both accounts have it open, picks its own video", r == .back && there(c) && count(c) == 2, (r as Any, c.ws))
            (c, r) = world { $0.add("1", theirs, [video]); $0.add("2", mine, [adsTab]) }
            check("[\(how)] YouTube, \(mine): only the other account has it, opens its own", r == .newTab && there(c) && count(c) == 2, (r as Any, c.ws))
            (c, r) = world { $0.add("1", theirs, [video]) }
            check("[\(how)] YouTube, \(mine): profile closed, opens it", r == .newWindow && there(c), (r as Any, c.ws))
        }
    }
    for (a, yes) in [(video, true), ("https://youtube.com/feed/subscriptions", true), ("https://studio.youtube.com/channel/1", false), ("https://music.youtube.com/", false), ("https://www.google.com/search?q=youtube.com", false)] {
        check("YouTube address \(a.prefix(50)) → \(yes)", tube(me).matches(a) == yes)
    }
    // AfterBoards: the past papers page, or a paper already being solved. The rest of the site doesn't count.
    let boards = JumpButton(id: "ab", name: "AfterBoards", glyph: "afterboards", a: [], b: [], kind: .web, target: "https://www.afterboards.in/attempt-past-year-paper",
                            match: ["afterboards.in/attempt-past-year-paper", "afterboards.in/exam"], profile: me)
    for (a, yes) in [("https://www.afterboards.in/attempt-past-year-paper", true), ("https://www.afterboards.in/attempt-past-year-paper?exam=x", true), ("https://www.afterboards.in/exam", true),
                     ("https://www.afterboards.in/exam?mid=1", true), ("https://www.afterboards.in/examples", false), ("https://www.afterboards.in/forums/ipmat/algebra", false), ("https://www.afterboards.in/", false)] {
        check("AfterBoards address \(a) → \(yes)", boards.matches(a) == yes)
    }
    do {
        let c = PretendChrome(); c.titlesTellOwner = true; c.menuTicks = true; c.slow = 3
        c.add("1", other, ["https://www.afterboards.in/exam"]); c.add("2", me, [mail, "https://www.afterboards.in/exam", adsTab])
        let r = try? Jumper(chrome: c).go(to: boards)
        check("AfterBoards: back to the paper being solved, in Work", r == .back && c.ws[0].id == "2" && c.ws[0].active == 2, (r as Any, c.ws))
    }
    // WhatsApp and Sheets live in Personal. An open spreadsheet counts as Sheets; other Google pages don't.
    let wa = JumpButton(id: "wa", name: "WhatsApp", glyph: "whatsapp", a: [], b: [], kind: .web, target: "https://web.whatsapp.com/", profile: other)
    let sheets = JumpButton(id: "sh", name: "Sheets", glyph: "sheets", a: [], b: [], kind: .web, target: "https://docs.google.com/spreadsheets/u/0/", match: ["docs.google.com/spreadsheets"], profile: other)
    let sheet = "https://docs.google.com/spreadsheets/d/abc/edit?gid=0#gid=0"
    for (x, a, yes) in [(wa, "https://web.whatsapp.com/", true), (wa, "https://web.whatsapp.com", true), (wa, "https://www.whatsapp.com/", false), (wa, "https://business.whatsapp.com/", false),
                        (sheets, "https://docs.google.com/spreadsheets/u/0/", true), (sheets, "https://docs.google.com/spreadsheets/u/0/?tgif=d", true), (sheets, sheet, true),
                        (sheets, "https://docs.google.com/document/d/abc/edit", false), (sheets, "https://drive.google.com/drive/u/0/home", false)] {
        check("\(x.name) address \(a) → \(yes)", x.matches(a) == yes)
    }
    for x in [wa, sheets] {
        func world(_ build: (PretendChrome) -> Void) -> (PretendChrome, Landing?) {
            let c = PretendChrome(); c.titlesTellOwner = true; c.menuTicks = true; c.slow = 3; build(c); return (c, try? Jumper(chrome: c).go(to: x))
        }
        func there(_ c: PretendChrome) -> Bool { c.who[c.ws[0].id] == other && x.matches(c.ws[0].tabs[c.ws[0].active - 1]) }
        var (c, r) = world { $0.add("1", me, [x.target]); $0.add("2", other, [mail, x.target]) }
        check("\(x.name): open in both profiles, goes to Personal's", r == .back && there(c), (r as Any, c.ws))
        (c, r) = world { $0.add("1", me, [x.target]); $0.add("2", other, [mail]) }
        check("\(x.name): only Work has it, opens in Personal", r == .newTab && there(c), (r as Any, c.ws))
        (c, r) = world { $0.add("1", me, [mail]) }
        check("\(x.name): Personal closed, opens it", r == .newWindow && there(c), (r as Any, c.ws))
    }
    // The guard's rules for staying open and shutting again. Each step is (seconds, what's seen, idle seconds).
    func vigil(_ steps: [(Double, Vigil.Sight, Double)], allow: Bool = true) -> Bool {
        let t = Date(timeIntervalSince1970: 1_000_000); var v = Vigil(); if allow { v.allow(t) }
        for (s, w, i) in steps { v.look(w, idle: i, now: t.addingTimeInterval(s)) }
        return v.open
    }
    func every(_ a: Double, _ b: Double, _ w: Vigil.Sight, _ idle: Double = 0) -> [(Double, Vigil.Sight, Double)] { stride(from: a, through: b, by: 0.5).map { ($0, w, idle) } }
    for (what, open, yes) in [
        ("no fingerprint: locked, however long you look", vigil(every(0, 100, .attended), allow: false), false),
        ("fingerprint, page still loading", vigil(every(0, 15, .gone)), true),
        ("fingerprint, but never got there", vigil(every(0, 21, .gone)), false),
        ("using it for 20 minutes", vigil(every(0, 1200, .attended)), true),
        ("a quick look at another tab and back", vigil(every(0, 10, .attended) + every(10.5, 14, .gone) + every(14.5, 20, .attended)), true),
        ("changed tab for 6 seconds, then back", vigil(every(0, 10, .attended) + every(10.5, 16.5, .gone) + every(17, 20, .attended)), false),
        ("in another app for 50 seconds, then back", vigil(every(0, 10, .attended) + every(10.5, 60, .shown) + every(60.5, 70, .attended)), true),
        ("in another app for over a minute", vigil(every(0, 10, .attended) + every(10.5, 71, .shown)), false),
        ("Mac asleep in between: locked at the first look", vigil(every(0, 10, .attended) + [(4000, .attended, 0)]), false),
        ("nobody touching the Mac for 5 minutes", vigil(every(0, 400, .attended) + [(400.5, .attended, 301)]), false),
        ("quiet for 4 minutes, watching something", vigil(every(0, 400, .attended) + [(400.5, .attended, 240)]), true)] {
        check("guard: \(what) → \(yes ? "open" : "locked")", open == yes)
    }

    // The fingerprint lock: opens for a matched finger and nothing else.
    let insta = JumpButton(id: "ig", name: "Instagram", glyph: "instagram", a: [], b: [], kind: .web, target: "https://www.instagram.com/", profile: other, locked: true)
    for (a, yes) in [("https://www.instagram.com/", true), ("https://instagram.com", true), ("https://www.instagram.com/direct/inbox/", true), ("https://www.instagram.com/reel/abc/?x=1", true),
                     ("https://www.youtube.com/", false), ("https://www.google.com/search?q=instagram.com", false), ("https://notinstagram.com/", false), ("https://instagram.com.evil.com/", false),
                     ("https://m.instagram.com/", true), ("https://accountscenter.instagram.com/x", true), ("view-source:https://www.instagram.com/", true), ("https://www.instagram.com./", true), ("HTTPS://WWW.INSTAGRAM.COM/", true), ("", false), ("chrome://newtab/", false)] {
        check("locked address \(a) → \(yes)", (JumpButton.guarding(a, in: [b, wa, insta]) != nil) == yes)
    }
    check("other buttons aren't locked", [b, wa, sheets, boards].allSatisfy { $0.locked != true } && JumpButton.guarding(wa.target, in: [b, wa, insta]) == nil)
    let old = #"[{"id":"x","name":"X","glyph":"meta","a":[0,0,0],"b":[0,0,0],"kind":"web","target":"https://x.com/","match":[]}]"#
    check("buttons saved before the lock still load", (try? JSONDecoder().decode([JumpButton].self, from: Data(old.utf8)))?.first?.locked == nil)
    check("the lock is kept when saved", (try? JSONDecoder().decode(JumpButton.self, from: JSONEncoder().encode(insta)))?.locked == true)
    var shut = insta; shut.glyph = "instagram+lock.fill"
    let off = shut.locking(false), on = off.locking(true)
    check("lock removed: icon loses its lock, guard lets it go", off.locked == nil && off.glyph == "instagram" && JumpButton.guarding(insta.target, in: [off]) == nil)
    check("lock put back", on == shut && JumpButton.guarding(insta.target, in: [on]) != nil)
    func press(_ ok: Bool, _ code: LAError.Code?) -> (Lock.Answer?, PretendFinger) {
        let f = PretendFinger(); f.ok = ok; f.error = code.map { LAError($0) }; Lock.fresh = { f }
        var got: Lock.Answer?; Lock.ask("Instagram") { got = $0 }
        RunLoop.main.run(until: Date().addingTimeInterval(0.03)); return (got, f)
    }
    var (got, f) = press(true, nil)
    check("matched finger opens it", got == .yes && f.asked == [.deviceOwnerAuthenticationWithBiometrics] && f.localizedFallbackTitle == "", got as Any)
    for c in [LAError.authenticationFailed, .userCancel, .systemCancel, .appCancel, .userFallback, .passcodeNotSet, .notInteractive, .invalidContext] {
        (got, f) = press(false, c); check("error \(c.rawValue): stays shut", got == .no, got as Any)
    }
    (got, f) = press(false, nil); check("no finger, no reason: stays shut", got == .no)
    for c in [LAError.biometryLockout, .biometryNotEnrolled, .biometryNotAvailable] {
        (got, f) = press(false, c); if case .unable(let why)? = got { check("error \(c.rawValue): stays shut and says why", why.contains("locked")) } else { check("error \(c.rawValue)", false, got as Any) }
    }
    do {
        let one = PretendFinger(), two = PretendFinger(); one.waits = true; two.ok = true
        var opened: [String] = []
        Lock.fresh = { one }; Lock.ask("Instagram") { if $0 == .yes { opened.append("one") } }
        Lock.fresh = { two }; Lock.ask("Instagram") { if $0 == .yes { opened.append("two") } }
        one.reply?(true, nil)                                       // a late answer to the replaced prompt
        RunLoop.main.run(until: Date().addingTimeInterval(0.03))
        check("clicking again replaces the first prompt, opens once", one.gone && opened == ["two"], opened)
    }
    do {
        // The card beside the key: it changes where the question appears, never the answer.
        var shown = 0, got: Lock.Answer?
        let f = PretendFinger(); f.ok = true; Lock.fresh = { f }
        Lock.ask("Instagram", to: "open Instagram", beside: { _ in shown += 1 }) { got = $0 }
        RunLoop.main.run(until: Date().addingTimeInterval(0.03)); check("card: a match opens", got == .yes && shown == 1, got as Any)
        let no = PretendFinger(); no.ok = false; no.error = LAError(.authenticationFailed); got = nil; Lock.fresh = { no }
        Lock.ask("Instagram", to: "open Instagram", beside: { _ in shown += 1 }) { got = $0 }
        RunLoop.main.run(until: Date().addingTimeInterval(0.03)); check("card: a wrong finger stays shut", got == .no, got as Any)
        var made: [PretendFinger] = []; got = nil
        Lock.fresh = { let p = PretendFinger(); p.ok = !made.isEmpty; p.error = LAError(.notInteractive); made.append(p); return p }
        Lock.ask("Instagram", to: "open Instagram", beside: { _ in }) { got = $0 }
        RunLoop.main.run(until: Date().addingTimeInterval(0.05)); check("card refused by macOS: its own window asks instead, once", made.count == 2 && got == .yes, made.count)
        let left = PretendFinger(); left.waits = true; got = nil; Lock.fresh = { left }
        Lock.ask("Instagram", to: "open Instagram", beside: { _ in }) { got = $0 }
        Lock.cancel(); check("clicking away calls it off", left.gone)
        left.reply?(false, LAError(.appCancel)); RunLoop.main.run(until: Date().addingTimeInterval(0.03)); check("called off: stays shut", got == .no, got as Any)
    }
    for (a, yes) in [("https://adsmanager.facebook.com/adsmanager/manage/campaigns?act=1", true), ("https://business.facebook.com/adsmanager/manage/ads", true),
                     ("https://www.facebook.com/adsmanager/manage", true), ("https://business.facebook.com/latest/home", false), ("https://www.facebook.com/", false),
                     ("https://www.facebook.com/adsmanagerfake", false), ("https://evil.com/adsmanager.facebook.com", false), ("chrome://newtab/", false), ("", false)] {
        check("address \(a.prefix(60)) → \(yes)", b.matches(a) == yes)
    }
    // Finding Chrome's profiles, from a made-up copy of the file Chrome keeps them in.
    do {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("jump-test-\(getpid())"), from = dir.appendingPathComponent("Local State"), to = dir.appendingPathComponent("profiles.json")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        func saved(_ json: String) -> [Profile]? {
            try? Data(json.utf8).write(to: from); try? FileManager.default.removeItem(at: to)
            return Profile.save(from: from.path, to: to.path) ? (try? Data(contentsOf: to)).flatMap { try? JSONDecoder().decode([Profile].self, from: $0) } : nil
        }
        let two = saved(#"{"profile":{"info_cache":{"Default":{"name":"Personal"},"Profile 2":{"name":"Work","gaia_name":"Sam Lee"}},"profiles_order":["Profile 2","Default"]}}"#)
        check("two profiles: both found, in Chrome's order", two?.map(\.folder) == ["Default", "Profile 2"] && two?.map(\.order) == [1, 0], two as Any)
        check("a signed-in profile also goes by its account's name", two?.last?.titles == ["Work", "Sam Lee", "Sam Lee (Work)"], two as Any)
        check("one profile: nothing to tell apart", saved(#"{"profile":{"info_cache":{"Default":{"name":"Personal"}}}}"#) == [])
        check("a file that isn't Chrome's: refused", saved("hello") == nil)
        check("no file: refused", !Profile.save(from: dir.path + "/none", to: to.path))
    }
    deckChecks { check($0, $1, $2) }
    print(fails == 0 ? "All passed" : "\(fails) failed"); exit(fails == 0 ? 0 : 1)
} }
