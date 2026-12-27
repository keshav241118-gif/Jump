// Jump: runs quietly, answers clicks on its widgets, and opens the Run bar on ⌥R.
import Cocoa
import SwiftUI
import Carbon.HIToolbox
import WidgetKit

final class KeyPanel: NSPanel {
    var onKey: (NSEvent) -> Bool = { _ in false }
    override var canBecomeKey: Bool { true }
    override func sendEvent(_ e: NSEvent) { if e.type == .keyDown, onKey(e) { return }; super.sendEvent(e) }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    let run = RunModel(), setup = SetupModel()
    let chrome = RealChrome()
    let watch = Guard()
    private let work = DispatchQueue(label: "jump.chrome", qos: .userInteractive)    // one conversation with Chrome at a time
    private var bar: KeyPanel!, setupPanel: KeyPanel?
    private var last: (id: String, at: Date)?, after: JumpButton?
    private var hotKey: EventHotKeyRef?
    private var picking = false, asks = 0, inBar = false
    /// Where a click came from, so its light and its fingerprint card appear on that very key.
    enum Origin { case desktop(Spot.Hit, Int), panel(CGRect), nowhere }

    func applicationDidFinishLaunching(_ n: Notification) {
        run.buttons = Shelf.load() ?? [.starter]
        if Shelf.load() == nil { try? Shelf.save(run.buttons) }
        WidgetCenter.shared.reloadAllTimelines()
        Light.shared.buttons = { [weak self] in self?.run.buttons ?? [] }
        Light.shared.start()
        wire()
        listen()
        work.async { [self] in chrome.report() }
        watch.buttons = { [weak self] in self?.run.buttons ?? [] }
        watch.leave = { [weak self] w in self?.work.async { self?.moveOn(w) } }
        watch.start()
        journal.notice("locked buttons: \(self.run.buttons.filter { $0.locked == true }.count), Touch ID ready: \(Lock.ready)")
    }

    func application(_ app: NSApplication, open urls: [URL]) {
        for u in urls where u.scheme == "jump" {
            switch u.host() {
            case "run": 
                guard let b = run.buttons.first(where: { $0.id == u.lastPathComponent }) else { continue }
                let key = Light.shared.find(b)
                journal.notice("clicked: \(key.map { "key \($0.hit.index + 1) of \($0.hit.plan.keys)" } ?? "not on the desktop", privacy: .public)")
                go(b, from: key.map { .desktop($0.hit, $0.layer) } ?? .nowhere)
            case "add": openBar(.add)
            default: openBar()
            }
        }
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { openBar(); return false }

    // MARK: jumping

    func go(_ b: JumpButton, from: Origin = .nowhere) {
        if let l = last, l.id == b.id, Date().timeIntervalSince(l.at) < 0.8 { return }      // a double click is one click
        last = (b.id, Date())
        let locked = b.locked == true
        switch from {
        case .desktop(let h, let layer):
            Light.shared.light(b, h, layer, hold: locked)
            // A breath, so the ring is seen before the windows slide back over it.
            guard locked else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { self.travel(b) }; return }
            confirm(b, to: "open \(b.name)", by: h.cap, not: { Light.shared.fade(0.25) }) { [self] in Light.shared.finish(); travel(b) }
        case .panel(let cap):
            run.lit = b.id; inBar = locked
            guard locked else { travel(b); closeBar(); return }
            confirm(b, to: "open \(b.name)", by: cap, not: { [self] in
                inBar = false; run.lit = nil
                if TouchCard.leftForAnotherApp { closeBar() } else if barOpen { bar.makeKeyAndOrderFront(nil); run.focus += 1 }
            }) { [self] in inBar = false; closeBar(); travel(b) }
        case .nowhere: unlock(b) { [self] in travel(b) }
        }
    }

    /// Runs it straight away, or after a fingerprint if there's a locked button to answer to.
    private func unlock(_ b: JumpButton?, then: @escaping () -> Void) {
        guard let b, b.locked == true else { then(); return }
        confirm(b, to: "open \(b.name)", then: then)
    }
    private func confirm(_ b: JumpButton, to what: String, by cap: CGRect? = nil, not: @escaping () -> Void = {}, then: @escaping () -> Void) {
        asks += 1; let n = asks
        Lock.ask(b.name, to: what, beside: cap.map { c in { TouchCard.show($0, to: what, by: c) } }) { [self] a in
            journal.notice("fingerprint: \(a == .yes ? "matched" : a == .no ? "not given" : "unavailable", privacy: .public)")
            guard n == asks else { return }             // answered by a newer click
            TouchCard.hide()
            if a != .yes { not() }
            switch a {
            case .yes: watch.allow(b.id); then()
            case .no: break
            case .unable(let why): openBar(); run.note = why
            }
        }
    }

    /// From a locked page to the nearest tab that isn't, or a fresh one.
    private func moveOn(_ window: String) {
        guard let w = (try? chrome.windows())?.first(where: { $0.id == window }) else { return }
        let all = DispatchQueue.main.sync { run.buttons }
        let free = w.tabs.indices.filter { JumpButton.guarding(w.tabs[$0], in: all) == nil }.min { abs($0 + 1 - w.active) < abs($1 + 1 - w.active) }
        if let free { try? chrome.select(free + 1, in: window) } else { try? chrome.open("chrome://newtab/", in: window) }
        DispatchQueue.main.async { self.watch.check() }
    }

    private func travel(_ b: JumpButton) {
        if b.kind == .file { openFile(URL(fileURLWithPath: b.target)); return }
        work.async { [self] in
            if chrome.running, !(Permission.tabs(ask: false) == true && (b.profile == nil || Permission.switching)) {
                DispatchQueue.main.async { self.after = b; self.showSetup() }
                return
            }
            let t = Date(), aside = Stage.uncover()
            do {
                let l = try Jumper(chrome: chrome).go(to: b)
                journal.notice("jump: \(l.rawValue, privacy: .public) in \(Int(Date().timeIntervalSince(t) * 1000)) ms, windows were aside: \(aside)")
                arrive()
                journal.notice("total \(Int(Date().timeIntervalSince(t) * 1000)) ms")
            } catch {
                journal.error("jump failed after \(Int(Date().timeIntervalSince(t) * 1000)) ms")
                let why = error.localizedDescription
                DispatchQueue.main.async { self.openBar(); self.run.note = "\(b.name) didn't open. \(why)" }
            }
        }
    }

    /// Stays with it until Chrome's front window is really in front of you.
    private func arrive() {
        guard let p = RealChrome.process else { return }       // still starting, and a new app always comes forward
        let r = Stage.arrive(p.processIdentifier, frame: { (try? self.chrome.windows())?.first?.frame }, raise: {
            if let w = (try? self.chrome.windows())?.first { try? self.chrome.raise(w.id) }
        })
        journal.notice("arrived: \(r.there), helped with: \(r.help.isEmpty ? "nothing" : r.help.joined(separator: ", "), privacy: .public)")
    }

    private func openFile(_ u: URL) {
        guard FileManager.default.fileExists(atPath: u.path) else { openBar(); run.note = "“\(u.lastPathComponent)” has moved or been deleted."; return }
        Stage.uncover()
        NSWorkspace.shared.open(u)
    }

    // MARK: the Run bar

    private func wire() {
        run.run = { [weak self] b, i in
            guard let self else { return }
            guard let i else { go(b); return }
            let k = Deck.panel(run.buttons.count + 1).cap(i), f = Light.flip(bar.frame)
            go(b, from: .panel(k.offsetBy(dx: f.minX + 40, dy: f.minY + 40 + RunBarView.field)))
        }
        run.close = { [weak self] in self?.closeBar() }
        run.openFile = { [weak self] in self?.openFile($0) }
        run.changed = { [weak self] in WidgetCenter.shared.reloadAllTimelines(); self?.watch.check() }
        run.confirm = { [weak self] b, what, then in self?.confirm(b, to: what, then: then) }
        run.goToTab = { [weak self] t in
            guard let me = self else { return }
            me.unlock(JumpButton.guarding(t.address, in: me.run.buttons)) {
                me.work.async { Stage.uncover(); try? me.chrome.select(t.index, in: t.window); try? me.chrome.raise(t.window); me.arrive() }
            }
        }
        run.openAddress = { [weak self] a in
            guard let me = self else { return }
            me.unlock(JumpButton.guarding(a, in: me.run.buttons)) {
                Stage.uncover()
                if let u = URL(string: a) { NSWorkspace.shared.open([u], withApplicationAt: RealChrome.app, configuration: NSWorkspace.OpenConfiguration()) }
            }
        }
        run.chooseFile = { [weak self] in
            self?.picking = true
            defer { self?.picking = false }
            let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = true; p.prompt = "Choose"
            p.directoryURL = URL(fileURLWithPath: "/Applications"); p.level = .modalPanel
            NSApp.activate()
            let u = p.runModal() == .OK ? p.url : nil
            self?.bar.makeKeyAndOrderFront(nil)
            return u
        }
        bar = panel(RunBarView(m: run), NSSize(width: RunBarView.width + 80, height: 700))
        bar.delegate = self
        bar.onKey = { [weak self] e in
            guard let self else { return false }
            // ⌘1 to ⌘9 press the keys.
            if run.page == .home, e.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command, let d = e.charactersIgnoringModifiers.flatMap({ Int($0) }), run.buttons.indices.contains(d - 1) {
                run.query = ""; run.run(run.buttons[d - 1], d - 1); return true
            }
            switch Int(e.keyCode) {
            case kVK_Escape: if inBar { Lock.cancel() } else if run.page == .home { closeBar() } else { run.page = .home; run.focus += 1 }; return true
            case kVK_DownArrow where run.page == .home: run.move(1); return true
            case kVK_UpArrow where run.page == .home: run.move(-1); return true
            default: return false
            }
        }
    }

    private func panel<V: View>(_ v: V, _ size: NSSize) -> KeyPanel {
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .floating; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.hidesOnDeactivate = false; p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let h = NSHostingView(rootView: v); h.sizingOptions = []; h.frame = NSRect(origin: .zero, size: size)
        p.contentView = h
        return p
    }
    private func place(_ p: NSPanel, _ rise: CGFloat) {
        let s = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        p.setFrameOrigin(NSPoint(x: s.midX - p.frame.width / 2, y: s.minY + s.height * rise - p.frame.height / 2))
    }

    func toggleBar() { barOpen ? closeBar() : openBar() }
    private var barOpen = false
    func openBar(_ page: RunModel.Page = .home) {
        barOpen = true
        run.reset(); run.page = page
        place(bar, 0.53)
        bar.alphaValue = 0
        bar.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { $0.duration = 0.12; bar.animator().alphaValue = 1 }
        if run.apps.isEmpty { DispatchQueue.global(qos: .userInitiated).async { let a = Self.findApps(); DispatchQueue.main.async { self.run.apps = a } } }
        work.async { [self] in
            guard chrome.running, Permission.tabs(ask: false) == true, let ws = try? chrome.windows().filter({ !$0.privateMode }) else { return }
            var who: Profile?
            if case .profile(let f) = chrome.currentProfile() { who = chrome.profiles.first { $0.folder == f } }
            let tabs = ws.flatMap { w in w.tabs.indices.map { OpenTab(window: w.id, index: $0 + 1, title: w.titles.indices.contains($0) ? w.titles[$0] : "", address: w.tabs[$0]) } }
            let front = ws.first.flatMap { w in tabs.first { $0.window == w.id && $0.index == w.active } }
            DispatchQueue.main.async {
                self.run.tabs = tabs
                if let f = front, f.address.hasPrefix("http") { self.run.front = (f, who) }
                if !self.run.query.isEmpty { self.run.search() }
            }
        }
    }
    private func closeBar() {
        guard barOpen else { return }
        barOpen = false
        if inBar { Lock.cancel() }
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.16; bar.animator().alphaValue = 0 }) { [self] in if !barOpen { bar.orderOut(nil); run.lit = nil } }
    }
    func windowDidResignKey(_ n: Notification) { if !picking, !(inBar && TouchCard.isUp) { closeBar() } }

    static func findApps() -> [(name: String, url: URL)] {
        let fm = FileManager.default, home = fm.homeDirectoryForCurrentUser
        var out: [String: URL] = [:]
        for d in ["/System/Applications", "/System/Applications/Utilities", "/Applications", "/Applications/Utilities", home.path + "/Applications"] {
            for f in (try? fm.contentsOfDirectory(atPath: d)) ?? [] where f.hasSuffix(".app") { out[String(f.dropLast(4))] = URL(fileURLWithPath: d + "/" + f) }
        }
        return out.map { ($0.key, $0.value) }.sorted { $0.name < $1.name }
    }

    /// ⌥R from anywhere. Needs no permission.
    private func listen() {
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, me in
            Unmanaged<AppDelegate>.fromOpaque(me!).takeUnretainedValue().toggleBar(); return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), nil)
        let r = RegisterEventHotKey(UInt32(kVK_ANSI_R), UInt32(optionKey), EventHotKeyID(signature: 0x4A4D5021, id: 1), GetApplicationEventTarget(), 0, &hotKey)
        if r != noErr { journal.error("the shortcut is taken (\(r))") }
    }

    // MARK: permissions

    private func showSetup() {
        setup.askSwitching = { Permission.askSwitching() }
        setup.askTabs = { DispatchQueue.global().async {
            if Permission.tabs(ask: true) == false {    // refused before, so macOS won't ask again
                DispatchQueue.main.async { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Automation")!) }
            }
        } }
        setup.close = { [weak self] in self?.setupPanel?.orderOut(nil); self?.setupPanel = nil; self?.after = nil }
        if setupPanel == nil {
            let p = panel(SetupView(m: setup), NSSize(width: 500, height: 500))
            place(p, 0.55); setupPanel = p
        }
        setupPanel?.orderFrontRegardless()
        Timer.scheduledTimer(withTimeInterval: 0.7, repeats: true) { [weak self] t in
            guard let self, setupPanel != nil else { t.invalidate(); return }
            DispatchQueue.global().async {
                let a = Permission.switching, b = Permission.tabs(ask: false) == true
                DispatchQueue.main.async {
                    self.setup.switching = a; self.setup.tabs = b
                    guard a, b, self.setupPanel != nil else { return }
                    t.invalidate()
                    let next = self.after
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { self.setup.close(); self.last = nil; if let next { self.go(next) } }
                    self.work.async { self.chrome.report() }
                }
            }
        }.fire()
    }
}

@main enum Main {
    static func main() {
        let given = CommandLine.arguments
        if given.count == 4, given[1] == "--profiles" { exit(Profile.save(from: given[2], to: given[3]) ? 0 : 1) }     // used by build.sh
        if given.count == 5, given[1] == "--rehearse", let pid = pid_t(given[2]) { Rehearsal.run(pid, given[3], given[4]); return }
        let app = NSApplication.shared, d = AppDelegate()
        app.delegate = d
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(d) { app.run() }
    }
}
