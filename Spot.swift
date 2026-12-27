// Finds the exact key on your desktop that was clicked. Only sizes and places of widgets, nothing they show.
import Foundation
import CoreGraphics

enum Spot {
    struct Window: Equatable { let id: CGWindowID, frame: CGRect }
    struct Hit: Equatable {
        let window: CGWindowID, plan: Deck.Plan, index: Int, widget: CGRect
        var cap: CGRect { plan.cap(index).offsetBy(dx: widget.minX, dy: widget.minY) }
    }

    /// macOS keeps the same small margin all around a widget inside its window.
    static func widget(in w: Window) -> (plan: Deck.Plan, frame: CGRect)? {
        for p in Deck.widgets {
            let x = (w.frame.width - p.width) / 2, y = (w.frame.height - p.height) / 2
            if (0...24).contains(x), abs(x - y) < 1.5 { return (p, w.frame.insetBy(dx: x, dy: y)) }
        }
        return nil
    }
    /// The key under this point.
    static func key(at point: CGPoint, in w: Window) -> Hit? {
        guard let (p, f) = widget(in: w), f.contains(point) else { return nil }
        let q = CGPoint(x: point.x - f.minX, y: point.y - f.minY)
        return (0..<p.keys).first { p.cell($0).contains(q) }.map { Hit(window: w.id, plan: p, index: $0, widget: f) }
    }
    /// The key of button number `n` that was just clicked at `point`, front window first. A single key can hold any button.
    static func clicked(_ n: Int, at point: CGPoint, in windows: [Window]) -> Hit? {
        windows.lazy.compactMap { key(at: point, in: $0) }.first { $0.plan.keys == 1 || $0.index == n }
    }
}
