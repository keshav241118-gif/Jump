// The desktop widgets: the controller in four sizes, and single keys.
// A click hands the button's id to the app, which does the jumping.
import WidgetKit
import SwiftUI

struct Moment: TimelineEntry { let date = Date.now; let plan: Deck.Plan, shown: [JumpButton] }

struct Source: TimelineProvider {
    var slot: Int?          // which button, in the widgets that show one

    private func moment(_ f: WidgetFamily) -> Moment {
        let plan = switch f { case .systemMedium: Deck.medium; case .systemLarge: Deck.large; case .systemExtraLarge: Deck.wide; case .systemExtraLargePortrait: Deck.tall; default: Deck.solo }
        let all = Shelf.load() ?? [.starter]
        return Moment(plan: plan, shown: slot.map { $0 <= all.count ? [all[$0 - 1]] : [] } ?? Array(all.prefix(plan.keys)))
    }
    func placeholder(in c: Context) -> Moment { moment(c.family) }
    func getSnapshot(in c: Context, completion: @escaping (Moment) -> Void) { completion(moment(c.family)) }
    /// Nothing changes by itself. The app asks for a new one whenever a button does.
    func getTimeline(in c: Context, completion: @escaping (Timeline<Moment>) -> Void) { completion(Timeline(entries: [moment(c.family)], policy: .never)) }
}

struct Controller: View {
    let m: Moment
    @Environment(\.widgetRenderingMode) private var mode
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let p = m.plan, f: Finish = mode != .fullColor ? .clear : scheme == .dark ? .dark : .light
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                ForEach(0..<p.keys, id: \.self) { i in
                    let b = i < m.shown.count ? m.shown[i] : nil, r = p.cell(i)
                    KeySlot(plan: p, i: i, button: b, finish: f, blank: i > m.shown.count).widgetAccentable().accessibilityHidden(true)
                    if p.keys > 1 {
                        Link(destination: b?.link ?? URL(string: "jump://add")!) { Color.white.opacity(0.001).contentShape(Rectangle()) }
                            .frame(width: r.width, height: r.height).position(x: r.midX, y: r.midY)
                            .accessibilityLabel(b.map { "Open \($0.name)" } ?? "Add a button")
                    }
                }
            }
            .frame(width: p.width, height: p.height)
            .scaleEffect(x: g.size.width / p.width, y: g.size.height / p.height, anchor: .topLeading)
        }
        .containerBackground(for: .widget) { f.body }
    }
}

struct OneKey: View {
    let m: Moment
    var body: some View {
        Controller(m: m).widgetURL(m.shown.first?.link ?? URL(string: "jump://add"))
            .accessibilityElement().accessibilityLabel(m.shown.first.map { "Open \($0.name)" } ?? "Add a button")
    }
}

// WidgetKit stops the extension if a name is put together from pieces, so these are plain strings.
func slot(_ n: Int, _ name: String, _ about: String) -> some WidgetConfiguration {
    StaticConfiguration(kind: "jump.slot.\(n)", provider: Source(slot: n)) { OneKey(m: $0) }
        .configurationDisplayName(name).description(about)
        .supportedFamilies([.systemSmall]).contentMarginsDisabled()
}
struct Slot1: Widget { var body: some WidgetConfiguration { slot(1, "First key", "One click to your first button.") } }
struct Slot2: Widget { var body: some WidgetConfiguration { slot(2, "Second key", "One click to your second button.") } }
struct Slot3: Widget { var body: some WidgetConfiguration { slot(3, "Third key", "One click to your third button.") } }
struct Slot4: Widget { var body: some WidgetConfiguration { slot(4, "Fourth key", "One click to your fourth button.") } }
struct All: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "jump.row", provider: Source()) { Controller(m: $0) }
            .configurationDisplayName("Controller").description("All your buttons, one click away.")
            .supportedFamilies([.systemExtraLarge, .systemExtraLargePortrait, .systemLarge, .systemMedium]).contentMarginsDisabled()
    }
}

@main struct JumpWidgets: WidgetBundle {
    var body: some Widget { All(); Slot1(); Slot2(); Slot3(); Slot4() }
}
