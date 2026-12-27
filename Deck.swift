// The controller: one body, round keys. Where every key sits and what it looks like, in every size.
// The widget draws it, the light after a click lands on it, and the panel behind ⌥R is built from the same keys.
import SwiftUI

enum Deck {
    /// One size of the controller, in points from its top left corner. `top` is the middle of the first row of keys.
    struct Plan: Equatable {
        let width, height: CGFloat, columns, rows: Int
        let side, top, pitch: CGFloat           // space left and right, first row, distance between rows
        let key, icon, type, drop: CGFloat      // key and symbol size, text size, from the key's edge down to the middle of its name
        var keys: Int { columns * rows }
        var size: CGSize { CGSize(width: width, height: height) }
        func centre(_ i: Int) -> CGPoint {
            CGPoint(x: side + (width - 2 * side) / CGFloat(columns) * (CGFloat(i % columns) + 0.5), y: top + CGFloat(i / columns) * pitch)
        }
        func cap(_ i: Int) -> CGRect { let c = centre(i); return CGRect(x: c.x - key / 2, y: c.y - key / 2, width: key, height: key) }
        /// Everything that counts as clicking this key. Neighbours touch, so no click falls between two keys.
        func cell(_ i: Int) -> CGRect {
            let x = i % columns, y = i / columns, w = (width - 2 * side) / CGFloat(columns), under = drop + type * 0.75
            func line(_ row: Int) -> CGFloat { row == 0 ? 0 : row == rows ? height : top + CGFloat(row) * pitch - key / 2 - (pitch - key - under) / 2 }
            let l = x == 0 ? 0 : side + CGFloat(x) * w, r = x == columns - 1 ? width : side + CGFloat(x + 1) * w
            return CGRect(x: l, y: line(y), width: r - l, height: line(y + 1) - line(y))
        }
    }
    static let solo = Plan(width: 164, height: 164, columns: 1, rows: 1, side: 0, top: 71, pitch: 0, key: 100, icon: 42, type: 13, drop: 17)
    static let medium = Plan(width: 344, height: 164, columns: 4, rows: 2, side: 8, top: 35, pitch: 76, key: 48, icon: 22, type: 11, drop: 11)
    static let large = Plan(width: 344, height: 344, columns: 3, rows: 3, side: 12, top: 54, pitch: 108, key: 72, icon: 31, type: 12, drop: 13)
    static let wide = Plan(width: 704, height: 344, columns: 4, rows: 2, side: 20, top: 76, pitch: 163, key: 108, icon: 44, type: 14, drop: 20)
    /// Stands upright, like a remote.
    static let tall = Plan(width: 344, height: 704, columns: 2, rows: 4, side: 24, top: 85, pitch: 168, key: 114, icon: 47, type: 14, drop: 20)
    static let widgets = [solo, medium, large, wide, tall]
    /// The panel behind ⌥R grows a row at a time.
    static func panel(_ keys: Int) -> Plan {
        let rows = max(2, (keys + 3) / 4)
        return Plan(width: 560, height: 34 + CGFloat(rows) * 128, columns: 4, rows: rows, side: 18, top: 66, pitch: 128, key: 84, icon: 35, type: 13, drop: 18)
    }
}

/// Graphite on a dark desktop, silver on a light one, and `clear` for when macOS tints or greys its widgets.
enum Finish {
    case dark, light, clear
    private func fade(_ a: Double, _ b: Double) -> LinearGradient { LinearGradient(colors: [Color(white: a), Color(white: b)], startPoint: .top, endPoint: .bottom) }
    var body: LinearGradient { self == .light ? fade(0.93, 0.85) : fade(0.135, 0.075) }
    /// Darker at the top and lighter at the bottom, so the key reads as dished.
    func dish(_ used: Bool) -> LinearGradient {
        switch self {
        case .dark: used ? fade(0.115, 0.225) : fade(0.075, 0.095)
        case .light: used ? fade(0.87, 0.985) : fade(0.84, 0.88)
        case .clear: LinearGradient(colors: [.white.opacity(used ? 0.10 : 0.03), .white.opacity(used ? 0.20 : 0.06)], startPoint: .top, endPoint: .bottom)
        }
    }
    var rim: LinearGradient { LinearGradient(colors: self == .light ? [.black.opacity(0.10), .black.opacity(0.03), .white] : [.white.opacity(0.05), .white.opacity(0.04), .white.opacity(0.30)], startPoint: .top, endPoint: .bottom) }
    var seam: Color { self == .dark ? .black.opacity(0.55) : self == .light ? .black.opacity(0.16) : .clear }
    var ink: Color { self == .light ? Color(white: 0.14) : Color(white: 0.96) }
    var name: Color { self == .light ? Color(white: 0.20) : Color(white: 0.87) }
    var quiet: Color { self == .light ? Color(white: 0.36) : Color(white: 0.60) }
}

/// One key. Lit, its symbol takes the button's own colour.
struct KeyCap: View {
    let glyph: String?, size: CGFloat, icon: CGFloat, finish: Finish
    var lit: [Color]?, over = false, blank = false
    var body: some View {
        ZStack {
            Circle().fill(finish.seam).padding(-size * 0.014).blur(radius: 1)
            Circle().fill(finish.dish(glyph != nil))
            if over { Circle().fill(finish == .light ? .black.opacity(0.05) : .white.opacity(0.07)) }
            Circle().strokeBorder(finish.rim, lineWidth: 0.75)
            if !blank { Mark(glyph: glyph ?? "plus", side: icon).foregroundStyle(glyph == nil ? finish.quiet : finish.ink) }
            if let lit { Mark(glyph: glyph ?? "plus", side: icon).foregroundStyle(LinearGradient(colors: lit, startPoint: .bottomLeading, endPoint: .topTrailing)).transition(.opacity) }
        }
        .frame(width: size, height: size)
    }
}

/// A key and its name, placed where the plan says. `i` past the last button is the free key.
struct KeySlot: View {
    let plan: Deck.Plan, i: Int, button: JumpButton?, finish: Finish
    var over = false, pressed = false, lit = false, blank = false       // blank: a free key after the one that says Add
    var body: some View {
        let c = plan.centre(i)
        ZStack(alignment: .topLeading) {
            KeyCap(glyph: button?.glyph, size: plan.key, icon: plan.icon, finish: finish, lit: lit ? button?.light : nil, over: over, blank: blank)
                .scaleEffect(pressed ? 0.95 : 1).position(c)
            Text(button?.name ?? (blank ? "" : "Add")).font(.system(size: plan.type, weight: .medium)).lineLimit(1).minimumScaleFactor(0.85)
                .foregroundStyle(button == nil ? finish.quiet : finish.name)
                .frame(width: (plan.width - 2 * plan.side) / CGFloat(plan.columns) - 4)
                .position(x: c.x, y: c.y + plan.key / 2 + plan.drop)
        }
        .frame(width: plan.width, height: plan.height)
    }
}

extension JumpButton {
    /// The button's own colour, as light.
    var light: [Color] {
        if b == [0.42, 0.02, 0.8] { return [Color(red: 1, green: 0.62, blue: 0.24), Color(red: 0.96, green: 0.22, blue: 0.42), Color(red: 0.70, green: 0.30, blue: 0.92)] }
        let c = Color(.sRGBLinear, red: Double(b[0]), green: Double(b[1]), blue: Double(b[2]))
        return [c, c]
    }
}
