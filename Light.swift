// What you see when you click a key on the desktop: that same key goes down, and a ring of its colour runs around it.
// It's drawn exactly over the key in the widget and underneath every window, so returning windows simply slide over it.
import SwiftUI
import AppKit
import LocalAuthentication
import LocalAuthenticationEmbeddedUI

final class LightModel: ObservableObject {
    @Published var hit: Spot.Hit?
    @Published var button: JumpButton?
    @Published var finish = Finish.dark
    @Published var shown = false
    @Published var down = false
    @Published var lit = false
    @Published var ring: CGFloat = 0
    @Published var wave = false
}

struct LightView: View {
    @ObservedObject var m: LightModel
    static let room: CGFloat = 48
    var body: some View {
        if let h = m.hit {
            let p = h.plan, c = p.centre(h.index), k = p.key, line = max(2, k * 0.028), light = m.button?.light ?? [.white, .white]
            let color = LinearGradient(colors: light, startPoint: .bottomLeading, endPoint: .topTrailing)
            ZStack {
                m.finish.body.frame(width: p.width, height: p.height).offset(x: p.width / 2 - c.x, y: p.height / 2 - c.y)     // the body behind it, seen as it moves
                    .mask { Circle().frame(width: k + 3, height: k + 3) }
                KeyCap(glyph: m.button?.glyph, size: k, icon: p.icon, finish: m.finish, lit: m.lit ? light : nil).scaleEffect(m.down ? 0.94 : 1)
                Circle().trim(from: 0.5 - m.ring / 2, to: 0.5 + m.ring / 2).stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(90)).frame(width: k + line, height: k + line)
                    .background { Circle().trim(from: 0.5 - m.ring / 2, to: 0.5 + m.ring / 2).stroke(color, lineWidth: line * 1.6).rotationEffect(.degrees(90)).blur(radius: k * 0.07).opacity(0.75) }
                Circle().stroke(color, lineWidth: line * 0.6).frame(width: k + line, height: k + line).scaleEffect(m.wave ? 1.24 : 1).opacity(m.wave ? 0 : m.ring >= 1 ? 0.6 : 0)
            }
            .frame(width: k + 2 * Self.room, height: k + 2 * Self.room)
            .opacity(m.shown ? 1 : 0)
        }
    }
}

final class Light {
    static let shared = Light()
    let m = LightModel()
    var buttons: () -> [JumpButton] = { [] }
    private var panel: NSPanel?, take = 0
    private var clicked: (at: CGPoint, when: Date)?
    private var ours: [CGWindowID: String?] = [:]       // the widget windows a click has already come from, and the button if they hold one
    private var watching: Any?

    /// Hearing where the mouse goes down needs no permission, and lets the key move the moment you press it.
    func start() {
        watching = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .leftMouseDragged]) { [weak self] e in
            guard let self else { return }
            let at = e.cgEvent?.location ?? Self.flip(NSEvent.mouseLocation)
            switch e.type {
            case .leftMouseDown:
                clicked = (at, Date())
                guard !ours.isEmpty, let w = Self.widgets(at: at).first, let known = ours[w.window.id], let h = Spot.key(at: at, in: w.window) else { return }
                let all = buttons(), b = h.plan.keys == 1 ? all.first { $0.id == known } : all.indices.contains(h.index) ? all[h.index] : nil
                press(b, h, w.layer)
            case .leftMouseDragged:                     // the widget is being moved, or the finger slid off
                if m.down, let c = clicked, hypot(c.at.x - at.x, c.at.y - at.y) > 4 { fade(0.1) }
            default:
                let n = take
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { if self.take == n, !self.m.lit { self.fade(0.15) } }
            }
        }
    }

    /// Which key on the desktop this click came from, if it came from one.
    func find(_ b: JumpButton) -> (hit: Spot.Hit, layer: Int)? {
        guard let n = buttons().firstIndex(where: { $0.id == b.id }) else { return nil }
        let at = clicked.flatMap { Date().timeIntervalSince($0.when) < 3 ? $0.at : nil } ?? Self.flip(NSEvent.mouseLocation)
        let ws = Self.widgets(at: at, covered: true)
        guard let h = Spot.clicked(n, at: at, in: ws.map(\.window)) else { return nil }
        ours[h.window] = .some(h.plan.keys == 1 ? b.id : nil)
        return (h, ws.first { $0.window.id == h.window }?.layer ?? 0)
    }

    // MARK: the moment itself

    private var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    private func place(_ b: JumpButton?, _ h: Spot.Hit, _ layer: Int) {
        let same = m.shown && m.hit == h && m.button?.id == b?.id
        take += 1
        if panel == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.ignoresMouseEvents = true; p.isReleasedWhenClosed = false
            p.hidesOnDeactivate = false; p.animationBehavior = .none
            p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            let v = NSHostingView(rootView: LightView(m: m)); v.sizingOptions = []
            p.contentView = v; panel = p
        }
        guard !same, let p = panel else { return }
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            m.hit = h; m.button = b; m.down = false; m.lit = false; m.ring = 0; m.wave = false; m.shown = true
            m.finish = NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .aqua ? .light : .dark
        }
        p.level = NSWindow.Level(rawValue: layer + 1)
        p.setFrame(Self.flip(h.cap.insetBy(dx: -LightView.room, dy: -LightView.room)), display: true)
        p.orderFrontRegardless()
    }

    func press(_ b: JumpButton?, _ h: Spot.Hit, _ layer: Int) {
        place(b, h, layer)
        withAnimation(.easeOut(duration: 0.07)) { m.down = !calm }
    }

    /// The click went through. `hold` keeps the ring on while a fingerprint is being asked for.
    func light(_ b: JumpButton, _ h: Spot.Hit, _ layer: Int, hold: Bool = false) {
        place(b, h, layer)
        let n = take
        withAnimation(.easeOut(duration: 0.07)) { m.down = !calm }
        withAnimation(calm ? .easeOut(duration: 0.15) : .easeInOut(duration: 0.26)) { m.ring = 1 }
        withAnimation(.easeOut(duration: 0.2)) { m.lit = true }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { if self.take == n { withAnimation(.spring(response: 0.28, dampingFraction: 0.55)) { self.m.down = false } } }
        if !hold { DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) { if self.take == n { self.finish() } } }
    }
    func finish() {
        guard m.shown else { return }
        if !calm { withAnimation(.easeOut(duration: 0.42)) { m.wave = true } }
        let n = take
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { if self.take == n { self.fade(0.3) } }
    }
    func fade(_ d: Double) {
        guard m.shown else { return }
        take += 1; let n = take
        withAnimation(.easeOut(duration: d)) { m.shown = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + d + 0.05) { if self.take == n { self.panel?.orderOut(nil); self.m.down = false; self.m.lit = false } }
    }

    // MARK: the desktop

    /// Widgets under a point, front to back. Unless `covered`, only one you can really see there.
    private static func widgets(at p: CGPoint, covered: Bool = false) -> [(window: Spot.Window, layer: Int)] {
        let me = ProcessInfo.processInfo.processIdentifier
        let desk = Set(NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").map(\.processIdentifier))
        var out: [(Spot.Window, Int)] = []
        for w in CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? [] {
            guard let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me, (w[kCGWindowAlpha as String] as? Double ?? 1) > 0,
                  let f = (w[kCGWindowBounds as String] as! CFDictionary?).flatMap({ CGRect(dictionaryRepresentation: $0) }), f.contains(p) else { continue }
            let layer = w[kCGWindowLayer as String] as? Int ?? 0
            if desk.contains(pid), layer < 0 { out.append((Spot.Window(id: w[kCGWindowNumber as String] as? CGWindowID ?? 0, frame: f), layer)) }
            else if !covered, layer == 0 { break }      // an ordinary window is in the way
        }
        return out
    }
    /// Window lists count from the top of the main screen, AppKit from the bottom.
    static func flip(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: (NSScreen.screens.first?.frame.maxY ?? 0) - p.y) }
    static func flip(_ r: CGRect) -> CGRect { CGRect(x: r.minX, y: (NSScreen.screens.first?.frame.maxY ?? 0) - r.maxY, width: r.width, height: r.height) }
}

// MARK: - Touch ID, next to the key that asked for it

/// Apple's own fingerprint view. The check itself still happens in macOS, and only the answer reaches Jump.
private struct Finger: NSViewRepresentable {
    let context: LAContext
    func makeNSView(context c: Context) -> LAAuthenticationView { LAAuthenticationView(context: context, controlSize: .small) }
    func updateNSView(_ v: LAAuthenticationView, context c: Context) {}
}

struct TouchView: View {
    let context: LAContext?, what: String
    var body: some View {
        HStack(spacing: 12) {
            Group { if let context { Finger(context: context) } else { Image(systemName: "touchid").resizable().foregroundStyle(.red) } }.frame(width: 32, height: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text("Touch ID").font(.system(size: 13, weight: .semibold))
                Text("to \(what)").font(.system(size: 12)).foregroundStyle(.white.opacity(0.7))
            }
        }
        .foregroundStyle(.white).lineLimit(1).fixedSize()
        .padding(.leading, 14).padding(.trailing, 20).frame(height: 56)
        .glassEffect(.regular.tint(.black.opacity(0.6)), in: .capsule)
        .environment(\.colorScheme, .dark).padding(20)
        .accessibilityElement(children: .combine)
    }
}

enum TouchCard {
    /// Has to be the active window, or macOS dims the fingerprint. It takes the keyboard without bringing Jump forward.
    private final class Card: NSPanel {
        var off: (() -> Void)?
        override var canBecomeKey: Bool { true }
        override func cancelOperation(_ s: Any?) { off?() }
        override func resignKey() { super.resignKey(); off?() }
    }
    private static var panel: Card?, outside: Any?, end: DispatchWorkItem?
    private(set) static var leftForAnotherApp = false
    static var isUp: Bool { panel != nil }

    /// `cap` is the key, measured from the top left of the main screen. Esc, clicking anywhere else, or waiting half a minute calls it off.
    static func show(_ c: LAContext, to what: String, by cap: CGRect) {
        hide()
        let v = NSHostingView(rootView: TouchView(context: c, what: what)), s = v.fittingSize, key = Light.flip(cap)
        let p = Card(contentRect: NSRect(origin: .zero, size: s), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.level = .popUpMenu; p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false; p.isReleasedWhenClosed = false; p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        p.contentView = v
        p.setFrameOrigin(spot(s, key, (NSScreen.screens.first { $0.frame.intersects(key) } ?? NSScreen.main)?.visibleFrame ?? key))
        p.alphaValue = 0; leftForAnotherApp = false; panel = p
        p.makeKeyAndOrderFront(nil); p.off = { Lock.cancel() }
        NSAnimationContext.runAnimationGroup { $0.duration = 0.16; p.animator().alphaValue = 1 }
        outside = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { _ in leftForAnotherApp = true; Lock.cancel() }
        let w = DispatchWorkItem { Lock.cancel() }; end = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 30, execute: w)
    }
    /// Just under the key, or just above it where there's no room below. `room` is the empty border around the card.
    static func spot(_ s: CGSize, _ key: CGRect, _ screen: CGRect, room: CGFloat = 20) -> CGPoint {
        let below = key.minY - 10 - (s.height - room), above = key.maxY + 10 - room
        return CGPoint(x: min(max(key.midX - s.width / 2, screen.minX - room), screen.maxX - s.width + room), y: below + room >= screen.minY ? below : above)
    }
    static func hide() {
        end?.cancel(); end = nil
        if let o = outside { NSEvent.removeMonitor(o); outside = nil }
        guard let p = panel else { return }
        panel = nil; p.off = nil              // closing isn't calling off, and a newer prompt may be waiting
        NSAnimationContext.runAnimationGroup({ $0.duration = 0.14; p.animator().alphaValue = 0 }) { p.orderOut(nil) }
    }
}
