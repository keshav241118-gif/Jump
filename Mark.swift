// The symbols on the keys, drawn as clean vector shapes so they're sharp at any size and in any colour.
// Shared by the app and the widget.
import SwiftUI
import AppKit
@preconcurrency import CoreGraphics

/// One symbol in a square. A name can carry a small badge: "youtube+book", "instagram+lock.fill".
struct Mark: View {
    let glyph: String, side: CGFloat
    var badge = true
    private var parts: (base: String, badge: String?) {
        let p = glyph.split(separator: "+", maxSplits: 1).map(String.init)
        return (p.first ?? glyph, badge && p.count == 2 ? p[1] : nil)
    }

    var body: some View {
        let p = parts, corner = CGRect(x: side * 0.66, y: side * 0.60, width: side * 0.42, height: side * 0.42)
        ZStack {
            base(p.base).frame(width: side, height: side)
                // Leaves a little air around the badge, the way SF Symbols do.
                .mask { Hole(cut: p.badge == nil ? nil : corner.insetBy(dx: -side * 0.055, dy: -side * 0.055), round: side * 0.16).fill(style: FillStyle(eoFill: true)) }
            if let b = p.badge {
                small(b).frame(width: corner.width, height: corner.height).position(x: corner.midX, y: corner.midY)
            }
        }
        .frame(width: side, height: side)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func base(_ name: String) -> some View {
        if let d = Drawn.all[name] {
            Drawn(path: d.path, fit: d.fit).fill(style: FillStyle(eoFill: d.evenOdd))
        } else if name.hasPrefix("letter:") {
            Text(name.dropFirst(7).uppercased()).font(.system(size: side * 0.92, weight: .semibold, design: .rounded))
        } else {
            Image(systemName: name).resizable().scaledToFit().padding(side * 0.06)
        }
    }
    @ViewBuilder private func small(_ name: String) -> some View {
        if name == "book" { Image(systemName: "book.fill").resizable().scaledToFit() }
        else { Image(systemName: name).resizable().scaledToFit().padding(name == "lock.fill" ? side * 0.015 : 0) }
    }
}

private struct Hole: Shape {
    let cut: CGRect?, round: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(r.insetBy(dx: -r.width * 0.2, dy: -r.height * 0.2))
        if let cut { p.addPath(Path(roundedRect: cut, cornerRadius: round)) }
        return p
    }
}

/// A logo as one path, in a unit square with y pointing up.
struct Drawn: Shape {
    let path: CGPath, fit: CGFloat
    func path(in r: CGRect) -> Path {
        let b = path.boundingBoxOfPath, s = min(r.width / b.width, r.height / b.height) * fit
        return Path(path).applying(CGAffineTransform(translationX: -b.midX, y: -b.midY).concatenating(.init(scaleX: s, y: -s)).concatenating(.init(translationX: r.midX, y: r.midY)))
    }

    /// `fit` evens them out by eye: a wide logo needs its full width, a solid square looks big early.
    static let all: [String: (path: CGPath, fit: CGFloat, evenOdd: Bool)] = [
        "meta": (Logo.path(Logo.meta, flipped: true), 1.06, true),
        "youtube": (Logo.youtube, 1.04, false),
        "afterboards": (Logo.afterboards, 1.04, false),
        "whatsapp": (Logo.whatsapp, 1.0, false),
        "sheets": (Logo.sheets, 0.96, false),
        "instagram": (Logo.instagram, 0.92, false),
        "plus": (Logo.plus, 0.62, false),
    ]
}

enum Logo {
    private static func round(_ r: CGRect, _ k: CGFloat) -> CGPath { CGPath(roundedRect: r, cornerWidth: k, cornerHeight: k, transform: nil) }
    private static func disc(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat) -> CGPath { CGPath(ellipseIn: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r), transform: nil) }

    static let plus = round(CGRect(x: 0, y: 0.44, width: 1, height: 0.12), 0.06).union(round(CGRect(x: 0.44, y: 0, width: 0.12, height: 1), 0.06))

    /// 24 wide, 17 tall, the play triangle a touch right of centre.
    static let youtube: CGPath = {
        let play = CGMutablePath()
        play.addLines(between: [CGPoint(x: -2.45, y: -3.75), CGPoint(x: -2.45, y: 3.75), CGPoint(x: 4.05, y: 0)]); play.closeSubpath()
        return round(CGRect(x: -12, y: -8.5, width: 24, height: 17), 4.6).subtracting(play)
    }()

    static let instagram: CGPath = {
        let frame = round(CGRect(x: 0, y: 0, width: 1, height: 1), 0.29).subtracting(round(CGRect(x: 0.088, y: 0.088, width: 0.824, height: 0.824), 0.208))
        let lens = disc(0.5, 0.5, 0.257).subtracting(disc(0.5, 0.5, 0.167))
        return frame.union(lens).union(disc(0.767, 0.767, 0.06))
    }()

    /// The speech bubble with its tail at the lower left. Business has a B inside.
    static let whatsapp: CGPath = {
        func bubble(_ r: CGFloat, _ tail: CGFloat) -> CGPath {
            let p = CGMutablePath()
            func on(_ deg: CGFloat, _ k: CGFloat) -> CGPoint { CGPoint(x: cos(deg * .pi / 180) * k, y: sin(deg * .pi / 180) * k) }
            p.addArc(center: .zero, radius: r, startAngle: 243 * .pi / 180, endAngle: 207 * .pi / 180, clockwise: false)
            p.addLine(to: on(224.2, tail)); p.addQuadCurve(to: on(225.8, tail), control: on(225, tail * 1.02)); p.closeSubpath()
            return p
        }
        let base = NSFont.systemFont(ofSize: 1.06, weight: .bold) as CTFont
        var ch: UniChar = 66, g: CGGlyph = 0
        CTFontGetGlyphsForCharacters(base, &ch, &g, 1)
        let b = CTFontCreatePathForGlyph(base, g, nil) ?? CGMutablePath(), box = b.boundingBoxOfPath
        var t = CGAffineTransform(translationX: 0.02 - box.midX, y: -box.midY)
        return bubble(1, 1.40).subtracting(bubble(0.815, 1.13)).union(b.copy(using: &t) ?? b)
    }()

    /// A page with a folded corner and a small table cut into it.
    static let sheets: CGPath = {
        let w: CGFloat = 0.74, f: CGFloat = 0.25, k: CGFloat = 0.085, p = CGMutablePath()
        p.move(to: CGPoint(x: k, y: 0)); p.addArc(tangent1End: CGPoint(x: w, y: 0), tangent2End: CGPoint(x: w, y: 1), radius: k)
        p.addArc(tangent1End: CGPoint(x: w, y: 1 - f), tangent2End: CGPoint(x: w - f, y: 1), radius: 0.03)
        p.addArc(tangent1End: CGPoint(x: w - f, y: 1), tangent2End: CGPoint(x: 0, y: 1), radius: 0.03)
        p.addArc(tangent1End: CGPoint(x: 0, y: 1), tangent2End: CGPoint(x: 0, y: 0), radius: k)
        p.addArc(tangent1End: CGPoint(x: 0, y: 0), tangent2End: CGPoint(x: w, y: 0), radius: k); p.closeSubpath()
        var out: CGPath = p
        let cw: CGFloat = 0.205, ch: CGFloat = 0.105, gap: CGFloat = 0.045
        for x in 0..<2 { for y in 0..<3 {
            out = out.subtracting(round(CGRect(x: w / 2 - cw - gap / 2 + CGFloat(x) * (cw + gap), y: 0.15 + CGFloat(y) * (ch + gap), width: cw, height: ch), 0.012))
        } }
        return out
    }()

    /// AfterBoards' mark: a round lowercase "a", lying on its side, wearing glasses. Measured off their logo.
    static let afterboards: CGPath = {
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x / 204, y: -y / 204) }
        let p = CGMutablePath()
        p.move(to: at(338, 226))
        p.addCurve(to: at(196, 274), control1: at(284, 186), control2: at(206, 194))
        p.addCurve(to: at(338, 324), control1: at(206, 354), control2: at(284, 362))
        p.addCurve(to: at(350, 350), control1: at(337, 338), control2: at(339, 351))
        p.addCurve(to: at(382, 330), control1: at(364, 348), control2: at(376, 340))
        p.addCurve(to: at(382, 214), control1: at(374, 292), control2: at(374, 252))
        p.addCurve(to: at(346, 200), control1: at(385, 203), control2: at(362, 198))
        p.addCurve(to: at(338, 226), control1: at(337, 202), control2: at(338, 214))
        p.closeSubpath()
        func glasses(_ extra: CGFloat) -> CGPath {
            let r = (35 + extra) / 204, a = at(214, 272), b = at(296, 272), h = (9 + extra * 2) / 204
            return disc(a.x, a.y, r).union(disc(b.x, b.y, r)).union(CGPath(rect: CGRect(x: a.x, y: a.y - h / 2 + 4 / 204, width: b.x - a.x, height: h), transform: nil))
        }
        return p.subtracting(glasses(9)).union(glasses(0))
    }()

    static let meta = "M6.915 4.03c-1.968 0-3.683 1.28-4.871 3.113C.704 9.208 0 11.883 0 14.449c0 .706.07 1.369.21 1.973a6.624 6.624 0 0 0 .265.86 5.297 5.297 0 0 0 .371.761c.696 1.159 1.818 1.927 3.593 1.927 1.497 0 2.633-.671 3.965-2.444.76-1.012 1.144-1.626 2.663-4.32l.756-1.339.186-.325c.061.1.121.196.183.3l2.152 3.595c.724 1.21 1.665 2.556 2.47 3.314 1.046.987 1.992 1.22 3.06 1.22 1.075 0 1.876-.355 2.455-.843a3.743 3.743 0 0 0 .81-.973c.542-.939.861-2.127.861-3.745 0-2.72-.681-5.357-2.084-7.45-1.282-1.912-2.957-2.93-4.716-2.93-1.047 0-2.088.467-3.053 1.308-.652.57-1.257 1.29-1.82 2.05-.69-.875-1.335-1.547-1.958-2.056-1.182-.966-2.315-1.303-3.454-1.303zm10.16 2.053c1.147 0 2.188.758 2.992 1.999 1.132 1.748 1.647 4.195 1.647 6.4 0 1.548-.368 2.9-1.839 2.9-.58 0-1.027-.23-1.664-1.004-.496-.601-1.343-1.878-2.832-4.358l-.617-1.028a44.908 44.908 0 0 0-1.255-1.98c.07-.109.141-.224.211-.327 1.12-1.667 2.118-2.602 3.358-2.602zm-10.201.553c1.265 0 2.058.791 2.675 1.446.307.327.737.871 1.234 1.579l-1.02 1.566c-.757 1.163-1.882 3.017-2.837 4.338-1.191 1.649-1.81 1.817-2.486 1.817-.524 0-1.038-.237-1.383-.794-.263-.426-.464-1.13-.464-2.046 0-2.221.63-4.535 1.66-6.088.454-.687.964-1.226 1.533-1.533a2.264 2.264 0 0 1 1.088-.285z"

    /// Enough of SVG's path language for simple logos.
    static func path(_ d: String, flipped: Bool = false) -> CGPath {
        let p = CGMutablePath(); let s = Array(d.unicodeScalars); var i = 0
        var cur = CGPoint.zero, start = CGPoint.zero, ctrl = CGPoint.zero, cmd: Character = "M"
        func skip() { while i < s.count, s[i] == " " || s[i] == "," { i += 1 } }
        func num() -> CGFloat {
            skip(); var t = "", dot = false
            while i < s.count {
                let c = Character(s[i])
                if c.isNumber || (c == "-" && t.isEmpty) || (c == "." && !dot) { if c == "." { dot = true }; t.append(c); i += 1 } else { break }
            }
            return CGFloat(Double(t) ?? 0)
        }
        func pt(_ rel: Bool) -> CGPoint { let x = num(), y = num(); return rel ? CGPoint(x: cur.x + x, y: cur.y + y) : CGPoint(x: x, y: y) }
        loop: while true {
            skip(); guard i < s.count else { break }
            let c = Character(s[i]); if c.isLetter { cmd = c; i += 1 }
            let rel = cmd.isLowercase
            switch cmd.lowercased() {
            case "m": cur = pt(rel); start = cur; p.move(to: cur); cmd = rel ? "l" : "L"; ctrl = cur
            case "l": cur = pt(rel); p.addLine(to: cur); ctrl = cur
            case "h": let x = num(); cur.x = rel ? cur.x + x : x; p.addLine(to: cur); ctrl = cur
            case "v": let y = num(); cur.y = rel ? cur.y + y : y; p.addLine(to: cur); ctrl = cur
            case "c": let a = pt(rel), b = pt(rel), e = pt(rel); p.addCurve(to: e, control1: a, control2: b); ctrl = b; cur = e
            case "s": let a = CGPoint(x: 2 * cur.x - ctrl.x, y: 2 * cur.y - ctrl.y), b = pt(rel), e = pt(rel); p.addCurve(to: e, control1: a, control2: b); ctrl = b; cur = e
            case "a": _ = num(); _ = num(); _ = num(); _ = num(); _ = num(); cur = pt(rel); p.addLine(to: cur); ctrl = cur   // tiny arcs only
            case "z": p.closeSubpath(); cur = start; ctrl = cur
            default: break loop
            }
        }
        var t = CGAffineTransform(scaleX: 1, y: -1)
        return flipped ? p.copy(using: &t) ?? p : p
    }
}
