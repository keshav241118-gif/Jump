// The guard: a locked page can't be seen in Chrome, however it was opened, until a fingerprint matches.
// It only ever asks Chrome for the address of the tab showing in each window. Nothing is stored or sent.
import Cocoa
import SwiftUI
import ApplicationServices

/// What Chrome is showing, asked directly rather than through a script, so it's cheap enough to do all day.
enum Eyes {
    struct Sight: Equatable { let window: String, button: String, front: Bool, numbers: [CGWindowID] }
    struct Win { let number: CGWindowID, pid: pid_t, frame: CGRect }

    private static func code(_ s: String) -> OSType { s.utf8.reduce(0) { $0 << 8 | OSType($1) } }
    private static func of(_ property: String, _ from: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        object("prop", "prop", NSAppleEventDescriptor(typeCode: code(property)), from)
    }
    private static func object(_ want: String, _ form: String, _ data: NSAppleEventDescriptor, _ from: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let r = NSAppleEventDescriptor.record()
        r.setDescriptor(NSAppleEventDescriptor(typeCode: code(want)), forKeyword: code("want"))
        r.setDescriptor(NSAppleEventDescriptor(enumCode: code(form)), forKeyword: code("form"))
        r.setDescriptor(data, forKeyword: code("seld"))
        r.setDescriptor(from, forKeyword: code("from"))
        return r.coerce(toDescriptorType: code("obj ")) ?? r
    }
    private static let windows: NSAppleEventDescriptor = {
        var all = code("all ")
        return object("cwin", "indx", NSAppleEventDescriptor(descriptorType: code("abso"), bytes: &all, length: 4)!, .null())
    }()
    /// One value per window, front to back. Nil if Chrome didn't answer.
    private static func get(_ what: NSAppleEventDescriptor, _ pid: pid_t) -> [NSAppleEventDescriptor]? {
        let e = NSAppleEventDescriptor(eventClass: code("core"), eventID: code("getd"), targetDescriptor: NSAppleEventDescriptor(processIdentifier: pid), returnID: -1, transactionID: 0)
        e.setParam(what, forKeyword: code("----"))
        guard let r = try? e.sendEvent(options: [.waitForReply, .neverInteract], timeout: 1.5) else { return nil }
        if let n = r.paramDescriptor(forKeyword: code("errn"))?.int32Value, n != 0 { return [-1728, -1719].contains(n) ? [] : nil }
        guard let l = r.paramDescriptor(forKeyword: code("----")) else { return [] }
        return l.numberOfItems > 0 ? (1...l.numberOfItems).compactMap { l.atIndex($0) } : []
    }

    /// Windows showing a locked page. `count` is how many windows there were.
    static func look(_ pid: pid_t, _ all: [JumpButton]) -> (sights: [Sight], count: Int)? {
        guard let a = get(of("URL ", of("acTa", windows)), pid) else { return nil }
        let hits = a.enumerated().compactMap { i, d in JumpButton.guarding(d.stringValue ?? "", in: all).map { (i, $0) } }
        guard !hits.isEmpty else { return ([], a.count) }
        guard let ids = get(of("ID  ", windows), pid), let names = get(of("pnam", windows), pid), let bounds = get(of("pbnd", windows), pid),
              ids.count == a.count, names.count == a.count, bounds.count == a.count else { return nil }
        let there = onScreen().filter { $0.pid == pid }, titled = titles(pid)
        return (hits.map { i, b in
            Sight(window: ids[i].stringValue ?? "\(ids[i].int32Value)", button: b.id, front: i == 0, numbers: match(names[i].stringValue ?? "", rect(bounds[i]), there, titled))
        }, a.count)
    }
    /// By title, then by place. If two can't be told apart, both: better to cover one too many.
    static func match(_ name: String, _ f: CGRect, _ there: [Win], _ titled: [(CGWindowID, String)]) -> [CGWindowID] {
        func near(_ w: Win) -> Bool { abs(w.frame.minX - f.minX) < 4 && abs(w.frame.minY - f.minY) < 4 && abs(w.frame.width - f.width) < 4 && abs(w.frame.height - f.height) < 4 }
        let named = name.isEmpty ? [] : there.filter { w in titled.contains { $0.0 == w.number && $0.1.hasPrefix(name) } }
        let both = named.filter(near)
        return (!both.isEmpty ? both : !named.isEmpty ? named : there.filter(near)).map(\.number)
    }
    private static func rect(_ b: NSAppleEventDescriptor) -> CGRect {
        if b.numberOfItems == 4 {
            let v = (1...4).map { CGFloat(b.atIndex($0)?.int32Value ?? 0) }
            return CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1])
        }
        guard b.data.count == 8 else { return .zero }       // the old rectangle type: top, left, bottom, right
        let v = b.data.withUnsafeBytes { p in (0..<4).map { CGFloat(p.loadUnaligned(fromByteOffset: $0 * 2, as: Int16.self)) } }
        return CGRect(x: v[1], y: v[0], width: v[3] - v[1], height: v[2] - v[0])
    }

    /// Is the cover above the window, with nothing much in between? Full screen keeps Chrome's toolbar there, over a thin strip of the page.
    static func sits(_ cover: CGWindowID, on n: CGWindowID, _ ws: [Win]) -> Bool {
        guard let c = ws.firstIndex(where: { $0.number == cover }), let w = ws.firstIndex(where: { $0.number == n }), c < w else { return false }
        let f = ws[w].frame
        return !ws[(c + 1)..<w].contains { let x = $0.frame.intersection(f); return !x.isEmpty && x.width * x.height > f.width * f.height * 0.08 }
    }

    static func onScreen() -> [Win] {       // ordinary windows, front to back
        (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []).compactMap { w in
            guard w[kCGWindowLayer as String] as? Int == 0, w[kCGWindowAlpha as String] as? Double ?? 1 > 0, let n = w[kCGWindowNumber as String] as? CGWindowID,
                  let f = (w[kCGWindowBounds as String] as! CFDictionary?).flatMap({ CGRect(dictionaryRepresentation: $0) }), f.width > 60, f.height > 60 else { return nil }
            return Win(number: n, pid: w[kCGWindowOwnerPID as String] as? pid_t ?? 0, frame: f)
        }
    }

    private static let number: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError)? =
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_AXUIElementGetWindow").map { unsafeBitCast($0, to: (@convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError).self) }
    private static func titles(_ pid: pid_t) -> [(CGWindowID, String)] {
        guard let number else { return [] }
        return windowElements(pid).compactMap { w in
            var n: CGWindowID = 0, t: CFTypeRef?
            guard number(w, &n) == .success, AXUIElementCopyAttributeValue(w, kAXTitleAttribute as CFString, &t) == .success, let t = t as? String else { return nil }
            return (n, t)
        }
    }
    static func windowElements(_ pid: pid_t) -> [AXUIElement] {
        let app = AXUIElementCreateApplication(pid); var v: CFTypeRef?
        AXUIElementSetMessagingTimeout(app, 1)
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success else { return [] }
        return v as? [AXUIElement] ?? []
    }
}

final class Guard {
    var buttons: () -> [JumpButton] = { [] }
    var chrome: () -> pid_t? = { RealChrome.process?.processIdentifier }
    var ask: (String, @escaping (Lock.Answer) -> Void) -> Void = Lock.ask
    var leave: (String) -> Void = { _ in }          // take that window to a different tab
    private(set) var covers: [CGWindowID: Cover] = [:]
    private var vigils: [String: Vigil] = [:], asked: Set<String> = [], sights: [Eyes.Sight] = []
    private let eyes = DispatchQueue(label: "jump.eyes", qos: .userInitiated)
    private var busy = false, again = false, away = false, ticks = 0, beat = 0, told = -1, pid: pid_t?
    private var timer: Timer?, follow: Timer?
    private var observer: (pid: pid_t, o: AXObserver)?
    private(set) var looks = 0, nudges = 0, spent = 0.0, windowsSeen = 0, silent = 0

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.check() }
        }
        // A window can't follow Chrome into a full-screen space by itself, so put the covers down again on the other side.
        ws.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            self?.covers.values.forEach { $0.panel.orderOut(nil) }; self?.settle()
        }
        for n in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.away = true; self?.shutAll() }
        }
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            ws.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.away = false; self?.check() }
        }
        DistributedNotificationCenter.default().addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.shutAll() }
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        t.tolerance = 0.1; RunLoop.main.add(t, forMode: .common); timer = t
        check()
    }
    func allow(_ id: String) { vigils[id, default: Vigil()].allow(Date()); refresh(); check() }
    func isOpen(_ id: String) -> Bool { vigils[id]?.open == true }
    func shutAll() { for k in vigils.keys { vigils[k]?.shut() }; asked = []; check() }

    /// Twice a second while Chrome is in front, every two seconds when it isn't.
    private func tick() {
        ticks += 1
        if chromeInFront || ticks % 4 == 0 { check() }
    }
    private var chromeInFront: Bool { pid != nil && pid == NSWorkspace.shared.frontmostApplication?.processIdentifier }

    func check() {
        if busy { again = true; return }
        let all = buttons().filter { $0.locked == true && $0.kind == .web }
        pid = chrome()              // looked up once per check; everything in between uses this
        guard !away, !all.isEmpty, let pid else { sights = []; refresh(); return }
        listen(pid)
        busy = true
        eyes.async { [weak self] in
            let t = Date(), r = Eyes.look(pid, all), took = Date().timeIntervalSince(t)
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false; self.looks += 1; self.spent += took
                if let r { self.silent = 0; self.windowsSeen = r.count; if !Stage.desktopShown { self.sights = r.sights } } else { self.silent += 1 }     // no answer: leave the covers as they are
                self.refresh()
                if self.again { self.again = false; self.check() }
            }
        }
    }

    private func refresh() {
        let now = Date(), front = chromeInFront && !Stage.desktopShown
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        for b in buttons() where b.locked == true {
            let mine = sights.filter { $0.button == b.id }
            vigils[b.id, default: Vigil()].look(mine.isEmpty ? .gone : front && mine.contains(where: \.front) ? .attended : .shown, idle: idle, now: now)
        }
        let shut = sights.filter { !isOpen($0.button) }
        asked.formIntersection(shut.map(\.window))
        var want: [CGWindowID: (Eyes.Sight, JumpButton)] = [:]
        for s in shut { if let b = buttons().first(where: { $0.id == s.button }) { for n in s.numbers { want[n] = (s, b) } } }
        for (n, c) in covers where want[n] == nil { covers[n] = nil; c.lift() }
        for (n, (s, b)) in want where covers[n] == nil {
            covers[n] = Cover(b, unlock: { [weak self] in self?.unlock(b) }, leave: { [weak self] in self?.leave(s.window) })
        }
        if looks > 0, told != covers.count { told = covers.count; journal.notice("guard: watching \(self.windowsSeen) windows, covering \(self.told)") }
        settle()
        if covers.isEmpty { follow?.invalidate(); follow = nil }
        else if follow == nil {
            let t = Timer(timeInterval: 0.08, repeats: true) { [weak self] _ in
                guard let self else { return }
                beat += 1
                if chromeInFront || beat % 4 == 0 { settle() }
            }
            RunLoop.main.add(t, forMode: .common); follow = t
        }
        // You just arrived at it: ask straight away, once.
        if front, let s = shut.first(where: { $0.front && !$0.numbers.isEmpty }), !asked.contains(s.window), let b = buttons().first(where: { $0.id == s.button }) {
            asked.insert(s.window); unlock(b)
        }
    }

    private func unlock(_ b: JumpButton) {
        covers.values.forEach { $0.model.note = nil }
        ask(b.name) { [weak self] a in
            journal.notice("guard: \(a == .yes ? "fingerprint matched" : "stays locked", privacy: .public)")
            switch a {
            case .yes: self?.allow(b.id)
            case .no: break
            case .unable(let why): self?.covers.values.forEach { $0.model.note = why }
            }
        }
    }

    /// Keeps each cover exactly over its window, and directly above it, wherever it goes.
    private func settle() {
        guard !covers.isEmpty, !Stage.desktopShown else { return }
        let ws = Eyes.onScreen()
        for (n, c) in covers {
            guard let w = ws.first(where: { $0.number == n }) else { c.panel.orderOut(nil); continue }
            c.fit(w.frame)
            if !Eyes.sits(CGWindowID(c.panel.windowNumber), on: n, ws) { c.panel.order(.above, relativeTo: Int(n)) }
        }
    }

    /// Chrome says when a window's title or place in the queue changes, so a page is covered at once and not at the next look.
    private func listen(_ pid: pid_t) {
        guard observer?.pid != pid, AXIsProcessTrusted() else { return }
        var o: AXObserver?
        let heard: AXObserverCallback = { _, _, what, me in
            let g = Unmanaged<Guard>.fromOpaque(me!).takeUnretainedValue()
            g.nudges += 1; g.check()
            if what as String != kAXTitleChangedNotification { g.titles() }
        }
        guard AXObserverCreate(pid, heard, &o) == .success, let o else { return }
        if let old = observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(old.o), .commonModes) }
        observer = (pid, o)
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes)
        let app = AXUIElementCreateApplication(pid)
        for n in [kAXFocusedWindowChangedNotification, kAXWindowCreatedNotification, kAXMainWindowChangedNotification, kAXWindowDeminiaturizedNotification] {
            AXObserverAddNotification(o, app, n as CFString, Unmanaged.passUnretained(self).toOpaque())
        }
        titles()
    }
    private func titles() {
        guard let (pid, o) = observer else { return }
        for w in Eyes.windowElements(pid) { AXObserverAddNotification(o, w, kAXTitleChangedNotification as CFString, Unmanaged.passUnretained(self).toOpaque()) }
    }
}

// MARK: - The cover

final class CoverModel: ObservableObject { @Published var note: String?; @Published var round: CGFloat = 16 }

final class Cover {
    let panel: KeyPanel, model = CoverModel()
    private final class Host<V: View>: NSHostingView<V> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

    init(_ b: JumpButton, unlock: @escaping () -> Void, leave: @escaping () -> Void) {
        panel = KeyPanel(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .normal; panel.isFloatingPanel = false; panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false; panel.animationBehavior = .none
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        let h = Host(rootView: CoverView(m: model, b: b, unlock: unlock, leave: leave)); h.sizingOptions = []
        panel.contentView = h
    }
    /// Takes a frame measured from the top left, the way window lists give it.
    func fit(_ f: CGRect) {
        guard let main = NSScreen.screens.first else { return }
        let r = NSRect(x: f.minX, y: main.frame.maxY - f.maxY, width: f.width, height: f.height)
        guard panel.frame != r else { return }
        model.round = NSScreen.screens.contains { $0.frame == r } ? 0 : 16
        panel.setFrame(r, display: true)
    }
    func lift() {
        let p = panel
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.22; p.animator().alphaValue = 0 }) { p.orderOut(nil); p.close() }
    }
}

struct CoverView: View {
    @ObservedObject var m: CoverModel
    let b: JumpButton, unlock: () -> Void, leave: () -> Void

    var body: some View {
        GeometryReader { g in
            let key = min(132, g.size.height * 0.3)
            ZStack {
                Finish.dark.body
                VStack(spacing: 0) {
                    KeyCap(glyph: b.glyph, size: key, icon: key * 0.41, finish: .dark).accessibilityHidden(true)
                    Text("\(b.name) is locked").font(.system(size: 26, weight: .semibold)).foregroundStyle(.white).padding(.top, 26)
                    if let n = m.note {
                        Text(n).font(.system(size: 14)).foregroundStyle(.white.opacity(0.75)).multilineTextAlignment(.center).frame(maxWidth: 420).padding(.top, 10)
                    }
                    HStack(spacing: 12) {
                        Chip(title: "Go to another tab", action: leave)
                        Chip(title: "Unlock with Touch ID", strong: true, action: unlock)
                    }
                    .padding(.top, 26)
                }
                .padding(24)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: m.round, style: .continuous))
        .environment(\.colorScheme, .dark)
        .ignoresSafeArea()
    }
}
