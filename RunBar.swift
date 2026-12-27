// The panel behind ⌥R: the same controller, live, under one field that finds buttons, open tabs, apps and websites.
import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// View-local state. Stands in for @State, whose macro only ships with full Xcode.
final class Box<T>: ObservableObject { @Published var value: T; init(_ v: T) { value = v } }

struct Found: Identifiable {
    let id: String, title: String, detail: String
    var picture: NSImage?, glyph: String?, symbol = "globe"
    let run: () -> Void
}
struct OpenTab { let window: String, index: Int, title: String, address: String }

/// The shape being made or changed in the editor.
struct Draft: Equatable {
    var id: String?, name = "", glyph = "star.fill", color = 0
    var kind = JumpButton.Kind.web, target = "", profile: String?, profileName: String?
}

final class RunModel: ObservableObject {
    enum Page { case home, add, edit }
    @Published var buttons: [JumpButton] = []
    @Published var query = "" { didSet { search() } }
    @Published var found: [Found] = []
    @Published var pick = 0
    @Published var page = Page.home
    @Published var draft = Draft()
    @Published var front: (tab: OpenTab, profile: Profile?)?
    @Published var note: String?
    @Published var lit: String?             // the key that was just pressed
    var tabs: [OpenTab] = [], apps: [(name: String, url: URL)] = []
    var focus = 0 { didSet { objectWillChange.send() } }

    var run: (JumpButton, Int?) -> Void = { _, _ in }        // and which key in the panel, if it was one
    var goToTab: (OpenTab) -> Void = { _ in }
    var openAddress: (String) -> Void = { _ in }
    var openFile: (URL) -> Void = { _ in }
    var close: () -> Void = {}
    var changed: () -> Void = {}
    var confirm: (JumpButton, String, @escaping () -> Void) -> Void = { _, _, _ in }        // runs it only after a matched finger
    var chooseFile: () -> URL? = { nil }

    static let colors: [(a: SIMD3<Float>, b: SIMD3<Float>)] = [
        (SIMD3(0, 0.18, 0.95), SIMD3(0.02, 0.42, 1)), (SIMD3(0.02, 0.6, 0.75), SIMD3(0.1, 0.9, 0.75)), (SIMD3(0.01, 0.55, 0.1), SIMD3(0.03, 0.75, 0.17)),
        (SIMD3(0.95, 0.2, 0.02), SIMD3(1, 0.36, 0.05)), (SIMD3(0.92, 0, 0.015), SIMD3(1, 0.05, 0.03)), (SIMD3(0.95, 0.06, 0.4), SIMD3(1, 0.3, 0.6)),
        (SIMD3(0.55, 0.08, 0.95), SIMD3(0.9, 0.2, 0.8)), (SIMD3(0.75, 0.8, 0.9), SIMD3(0.95, 0.95, 1)),
        (SIMD3(0.002, 0.26, 0.09), SIMD3(0.008, 0.42, 0.15)), (SIMD3(1, 0.22, 0.01), SIMD3(0.42, 0.02, 0.8))]
    static let symbols = ["star.fill", "play.fill", "chart.bar.fill", "envelope.fill", "cart.fill", "folder.fill", "globe", "bubble.left.fill",
                          "camera.fill", "bolt.fill", "heart.fill", "book.fill", "gearshape.fill", "house.fill"]

    func reset() { page = .home; query = ""; pick = 0; note = nil; front = nil; lit = nil; focus += 1 }

    // MARK: finding

    /// Whole words first, then starts of words, then letters in order.
    static func score(_ text: String, _ query: String) -> Int {
        let t = text.lowercased(), q = query.lowercased()
        if t == q { return 100 }
        if t.hasPrefix(q) { return 80 }
        if t.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).contains(where: { $0.hasPrefix(q) }) { return 60 }
        if t.contains(q) { return 40 }
        guard q.count > 2, t.count < 40 else { return 0 }
        var rest = Substring(t)
        for c in q { guard let i = rest.firstIndex(of: c) else { return 0 }; rest = rest[rest.index(after: i)...] }
        return 15
    }

    static func address(_ q: String) -> String? {
        guard !q.contains(" "), q.contains("."), let u = URL(string: q.contains("://") ? q : "https://\(q)"), let h = u.host(),
              let end = h.split(separator: ".").last, end.count > 1, end.allSatisfy(\.isLetter), ["http", "https"].contains(u.scheme ?? "") else { return nil }
        return u.absoluteString
    }

    func search() {
        pick = 0
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { found = []; return }
        var all: [(Int, Found)] = []
        for b in buttons {
            let s = max(Self.score(b.name, q), Self.score(b.profileName ?? "", q) / 2)
            if s > 0 { all.append((s + 30, Found(id: "b\(b.id)", title: b.name, detail: b.profileName ?? "", glyph: b.glyph) { [self] in run(b, nil) })) }
        }
        for t in tabs {
            let host = JumpButton.plain(URL(string: t.address)?.host() ?? ""), s = max(Self.score(t.title, q), Self.score(host, q))
            if s > 15 { all.append((s + 10, Found(id: "t\(t.window).\(t.index)", title: t.title.isEmpty ? host : t.title, detail: "Open tab, \(host)", symbol: "macwindow") { [self] in goToTab(t) })) }
        }
        for a in apps {
            let s = Self.score(a.name, q)
            if s > 0 { all.append((s, Found(id: "a\(a.url.path)", title: a.name, detail: "App", picture: NSWorkspace.shared.icon(forFile: a.url.path)) { [self] in openFile(a.url) })) }
        }
        var top = all.sorted { ($0.0, $1.1.title.count) > ($1.0, $0.1.title.count) }.prefix(6).map(\.1)
        if let a = Self.address(q) { top.insert(Found(id: "web", title: q, detail: "Open website") { [self] in openAddress(a) }, at: 0) }
        let s = "https://www.google.com/search?q=" + (q.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "")
        top.append(Found(id: "google", title: "Search Google for “\(q)”", detail: "", symbol: "magnifyingglass") { [self] in openAddress(s) })
        found = top
    }

    func move(_ by: Int) { if !found.isEmpty { pick = (pick + by + found.count) % found.count } }
    func go() { if found.indices.contains(pick) { let f = found[pick]; close(); f.run() } }

    // MARK: adding and changing

    func startWithTab() {
        guard let f = front else { return }
        let host = JumpButton.plain(URL(string: f.tab.address)?.host() ?? "")
        // "mail.google.com" is Mail, "github.com" is Github
        let parts = host.split(separator: ".").map(String.init)
        let site = (parts.count > 2 && parts[0].count > 2 ? parts[0] : parts.dropLast().last ?? host).capitalized
        draft = Draft(id: nil, name: site, glyph: "letter:\(site.prefix(1))", color: abs(host.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) % 7 }),
                      kind: .web, target: f.tab.address, profile: f.profile?.folder, profileName: f.profile?.shown)
        page = .edit
    }
    func startWithFile() {
        guard let u = chooseFile() else { return }
        let n = u.deletingPathExtension().lastPathComponent
        var folder: ObjCBool = false
        FileManager.default.fileExists(atPath: u.path, isDirectory: &folder)
        draft = Draft(id: nil, name: n, glyph: folder.boolValue && u.pathExtension != "app" ? "folder.fill" : "letter:\(n.prefix(1))", color: 3, kind: .file, target: u.path)
        page = .edit
    }
    func edit(_ b: JumpButton) {
        let c = Self.colors.firstIndex { [$0.b.x, $0.b.y, $0.b.z] == b.b } ?? 0
        draft = Draft(id: b.id, name: b.name, glyph: b.glyph, color: c, kind: b.kind, target: b.target, profile: b.profile, profileName: b.profileName)
        page = .edit
    }
    /// A locked button only goes with its owner's fingerprint, or removing it would be a way around the lock.
    func remove(_ b: JumpButton) {
        let go = { [self] in buttons.removeAll { $0.id == b.id }; store() }
        if b.locked == true { confirm(b, "remove \(b.name) and its lock", go) } else { go() }
    }
    func setLock(_ on: Bool, _ b: JumpButton) {
        confirm(b, on ? "lock \(b.name)" : "remove the lock on \(b.name)") { [self] in
            guard let i = buttons.firstIndex(where: { $0.id == b.id }) else { return }
            buttons[i] = b.locking(on); store()
        }
    }
    func first(_ b: JumpButton) { buttons.removeAll { $0.id == b.id }; buttons.insert(b, at: 0); store() }
    private func store() {
        do { try Shelf.save(buttons); changed() } catch { note = "Couldn't save. \(error.localizedDescription)" }
    }

    func save() {
        let d = draft, name = d.name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let c = Self.colors[d.color], old = buttons.firstIndex { $0.id == d.id }
        var b = old.map { buttons[$0] } ?? JumpButton(id: UUID().uuidString.lowercased(), name: "", glyph: "", a: [], b: [], kind: d.kind, target: d.target, profile: d.profile, profileName: d.profileName)
        b.name = name; b.glyph = d.glyph; b.a = [c.a.x, c.a.y, c.a.z]; b.b = [c.b.x, c.b.y, c.b.z]
        if let old { buttons[old] = b } else { buttons.append(b) }
        store()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { page = .home }
        focus += 1
    }
}

// MARK: - Views

struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.scaleEffect(configuration.isPressed ? 0.93 : 1).animation(.spring(response: 0.2, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

/// A key you can really press: it brightens under the pointer, goes down, and takes its colour.
struct LiveKey: View {
    let plan: Deck.Plan, i: Int, button: JumpButton?, lit: Bool
    let action: () -> Void
    @StateObject private var over = Box(false)
    private struct Down: ButtonStyle {
        let area, cap: CGRect, slot: (Bool) -> KeySlot
        func makeBody(configuration c: Configuration) -> some View {
            slot(c.isPressed).contentShape(Path(area)).contentShape(.focusEffect, Path(ellipseIn: cap)).animation(.spring(response: 0.22, dampingFraction: 0.6), value: c.isPressed)
        }
    }
    var body: some View {
        let r = plan.cell(i), c = plan.cap(i), line = plan.key * 0.03
        Button(action: action) { EmptyView() }
            .buttonStyle(Down(area: r, cap: c) { KeySlot(plan: plan, i: i, button: button, finish: .dark, over: over.value, pressed: $0, lit: lit) })
            .overlay {
                Circle().trim(from: lit ? 0 : 0.5, to: lit ? 1 : 0.5).stroke(LinearGradient(colors: button?.light ?? [.white, .white], startPoint: .bottomLeading, endPoint: .topTrailing), style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(90)).frame(width: c.width + line, height: c.height + line).opacity(lit ? 1 : 0).position(x: c.midX, y: c.midY).allowsHitTesting(false)
            }
            .onHover { over.value = $0 }
            .animation(.easeOut(duration: 0.15), value: over.value).animation(.easeInOut(duration: 0.24), value: lit)
            .accessibilityLabel(button.map { "Open \($0.name)" } ?? "Add a button")
    }
}

struct Chip: View {
    let title: String
    var strong = false
    let action: () -> Void
    @StateObject private var over = Box(false)
    var body: some View {
        Button(action: action) {
            Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                .foregroundStyle(strong ? .black : .white).padding(.horizontal, 16).frame(height: 34)
                .background(Capsule().fill(.white.opacity(strong ? (over.value ? 1 : 0.92) : (over.value ? 0.2 : 0.12))))
                .contentShape(Capsule())
        }
        .buttonStyle(Press()).onHover { over.value = $0 }
    }
}

struct RunBarView: View {
    @ObservedObject var m: RunModel
    @FocusState private var typing: Bool
    static let width: CGFloat = 560, field: CGFloat = 65

    var body: some View {
        Group {
            switch m.page {
            case .home: home
            case .add: adding
            case .edit: editor
            }
        }
        .frame(width: Self.width)
        .fixedSize(horizontal: false, vertical: true)
        .glassEffect(.regular.tint(.black.opacity(0.6)), in: .rect(cornerRadius: 30))
        .environment(\.colorScheme, .dark)
        .padding(40)
        .frame(maxHeight: .infinity, alignment: .top)
        .onChange(of: m.focus) { typing = true }
        .onAppear { typing = true }
    }

    private var home: some View {
        VStack(spacing: 0) {
            TextField("", text: Binding(get: { m.query }, set: { m.query = $0 }), prompt: Text("Run anything").foregroundStyle(.white.opacity(0.5)))
                .textFieldStyle(.plain).font(.system(size: 22, weight: .medium)).foregroundStyle(.white)
                .focused($typing).padding(.horizontal, 26).frame(height: 64)
                .onSubmit { m.go() }
            Rectangle().fill(.white.opacity(0.1)).frame(height: 1)
            if m.query.trimmingCharacters(in: .whitespaces).isEmpty {
                let plan = Deck.panel(m.buttons.count + 1)
                ZStack(alignment: .topLeading) {
                    ForEach(0...m.buttons.count, id: \.self) { i in
                        let b = i < m.buttons.count ? m.buttons[i] : nil
                        LiveKey(plan: plan, i: i, button: b, lit: b != nil && m.lit == b?.id) {
                            if let b { m.run(b, i) } else { withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { m.page = .add } }
                        }
                        .contextMenu {
                            if let b {
                                Button("Edit…") { m.edit(b) }
                                if i > 0 { Button("Move to First") { m.first(b) } }
                                if b.kind == .web { Button(b.locked == true ? "Remove Lock…" : "Lock with Touch ID…") { m.close(); m.setLock(b.locked != true, b) } }
                                Divider()
                                Button(b.locked == true ? "Remove…" : "Remove", role: .destructive) { m.remove(b) }
                            }
                        }
                    }
                }
                .frame(width: plan.width, height: plan.height)
            } else {
                VStack(spacing: 2) {
                    ForEach(Array(m.found.enumerated()), id: \.element.id) { i, f in
                        HStack(spacing: 12) {
                            Group {
                                if let g = f.glyph { KeyCap(glyph: g, size: 28, icon: 14, finish: .dark) }
                                else if let p = f.picture { Image(nsImage: p).resizable().scaledToFill() }
                                else { Image(systemName: f.symbol).font(.system(size: 15, weight: .medium)).foregroundStyle(.white.opacity(0.85)) }
                            }
                            .frame(width: 30, height: 30)
                            Text(f.title).font(.system(size: 14, weight: .medium)).foregroundStyle(.white)
                            Spacer(minLength: 12)
                            Text(f.detail).font(.system(size: 12)).foregroundStyle(.white.opacity(0.65))
                        }
                        .lineLimit(1).padding(.horizontal, 14).frame(height: 44)
                        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.white.opacity(m.pick == i ? 0.15 : 0)))
                        .contentShape(Rectangle())
                        .onHover { if $0 { m.pick = i } }
                        .onTapGesture { m.pick = i; m.go() }
                        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
                    }
                }
                .padding(10)
            }
            if let n = m.note { Text(n).font(.system(size: 12)).foregroundStyle(.white.opacity(0.8)).padding(.bottom, 16) }
        }
    }

    private var adding: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Add a button").font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
            if let f = m.front {
                option("macwindow", "The Chrome tab in front", f.tab.title + (f.profile.map { ", \($0.shown)" } ?? "")) { m.startWithTab() }
            } else {
                option("macwindow", "The Chrome tab in front", "Open the page you want in Chrome first") {}.opacity(0.5).disabled(true)
            }
            option("folder", "An app, file or folder", "Pick anything on your Mac") { m.startWithFile() }
            HStack { Spacer(); Chip(title: "Cancel") { m.page = .home; m.focus += 1 } }
        }
        .padding(26)
    }
    private func option(_ symbol: String, _ title: String, _ detail: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: symbol).font(.system(size: 22, weight: .medium)).frame(width: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    Text(detail).font(.system(size: 12)).opacity(0.65).lineLimit(1)
                }
                Spacer()
            }
            .foregroundStyle(.white).padding(.horizontal, 18).frame(height: 68)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white.opacity(0.09)))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press())
    }

    private var editor: some View {
        HStack(alignment: .top, spacing: 26) {
            KeyCap(glyph: m.draft.glyph, size: 132, icon: 54, finish: .dark)
                .overlay { Circle().stroke(shade(m.draft.color), lineWidth: 4).padding(-2).background { Circle().stroke(shade(m.draft.color), lineWidth: 6).blur(radius: 9).opacity(0.7) } }
                .padding(.top, 4).frame(width: 150).animation(.easeOut(duration: 0.2), value: m.draft)
            VStack(alignment: .leading, spacing: 18) {
                TextField("Name", text: Binding(get: { m.draft.name }, set: { m.draft.name = $0 }))
                    .textFieldStyle(.plain).font(.system(size: 22, weight: .semibold)).foregroundStyle(.white).onSubmit { m.save() }
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 7), count: 8), alignment: .leading, spacing: 8) {
                    ForEach(glyphs, id: \.self) { g in
                        Button { m.draft.glyph = g } label: {
                            Mark(glyph: g, side: 18)
                            .foregroundStyle(.white).frame(width: 34, height: 34)
                            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.white.opacity(m.draft.glyph == g ? 0.3 : 0.08)))
                        }
                        .buttonStyle(Press()).accessibilityLabel(["meta": "Meta", "youtube": "YouTube", "youtube+book": "YouTube with a book", "afterboards": "AfterBoards", "whatsapp": "WhatsApp Business", "sheets": "Google Sheets", "instagram+lock.fill": "Instagram with a lock"][g] ?? g)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(RunModel.colors.indices, id: \.self) { i in
                        Button { m.draft.color = i } label: {
                            Circle().fill(shade(i)).frame(width: 22, height: 22)
                                .overlay { Circle().strokeBorder(.white, lineWidth: 2).padding(-4).opacity(m.draft.color == i ? 1 : 0) }
                        }
                        .buttonStyle(Press()).accessibilityLabel("Colour \(i + 1)")
                    }
                }
                HStack(spacing: 10) {
                    Spacer()
                    Chip(title: "Cancel") { m.page = .home; m.focus += 1 }
                    Chip(title: "Save", strong: true) { m.save() }
                }
            }
        }
        .padding(26)
    }
    private var glyphs: [String] {
        let letter = "letter:\(m.draft.name.trimmingCharacters(in: .whitespaces).prefix(1).uppercased())"
        return (letter == "letter:" ? [] : [letter]) + ["meta", "youtube", "youtube+book", "afterboards", "whatsapp", "sheets", "instagram+lock.fill"] + RunModel.symbols
    }
    /// The light this choice gives the key.
    private func shade(_ i: Int) -> LinearGradient {
        let c = RunModel.colors[i], b = JumpButton(id: "", name: "", glyph: "", a: [c.a.x, c.a.y, c.a.z], b: [c.b.x, c.b.y, c.b.z], kind: .web, target: "")
        return LinearGradient(colors: b.light, startPoint: .bottomLeading, endPoint: .topTrailing)
    }
}

// MARK: - First-time permissions

final class SetupModel: ObservableObject {
    @Published var switching = false
    @Published var tabs = false
    var askSwitching: () -> Void = {}
    var askTabs: () -> Void = {}
    var close: () -> Void = {}
}

struct SetupView: View {
    @ObservedObject var m: SetupModel
    var body: some View {
        VStack(spacing: 20) {
            KeyCap(glyph: "youtube", size: 96, icon: 40, finish: .dark)
            VStack(spacing: 6) {
                Text("Two switches, once").font(.system(size: 22, weight: .semibold))
                Text("Jump needs both to find your tabs in Chrome.").font(.system(size: 13)).opacity(0.7)
            }
            VStack(spacing: 10) {
                row("Control Chrome", "Lets Jump see and open tabs", m.tabs, m.askTabs)
                row("Accessibility", "Lets Jump pick the right Chrome profile", m.switching, m.askSwitching)
            }
            Chip(title: m.tabs && m.switching ? "Done" : "Later", strong: m.tabs && m.switching) { m.close() }
        }
        .foregroundStyle(.white).padding(28).frame(width: 420)
        .glassEffect(.regular.tint(.black.opacity(0.6)), in: .rect(cornerRadius: 34))
        .environment(\.colorScheme, .dark).padding(40)
    }
    private func row(_ title: String, _ detail: String, _ on: Bool, _ ask: @escaping () -> Void) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 14, weight: .semibold))
                Text(detail).font(.system(size: 12)).opacity(0.65)
            }
            Spacer()
            if on { Image(systemName: "checkmark.circle.fill").font(.system(size: 24)).foregroundStyle(.green).transition(.scale.combined(with: .opacity)).accessibilityLabel("On") }
            else { Chip(title: "Turn on", action: ask) }
        }
        .padding(.horizontal, 18).frame(height: 64)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white.opacity(0.08)))
        .animation(.spring(response: 0.35, dampingFraction: 0.7), value: on)
    }
}
