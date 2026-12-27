// Renders the app icon: the controller's own keys, one of them lit.
import SwiftUI
import AppKit
struct AppIcon: View {
    var body: some View {
        let s: CGFloat = 824, key: CGFloat = 296, gap: CGFloat = 60
        ZStack {
            Finish.dark.body
            VStack(spacing: gap) {
                ForEach(0..<2, id: \.self) { y in
                    HStack(spacing: gap) {
                        ForEach(0..<2, id: \.self) { x in
                            KeyCap(glyph: "", size: key, icon: 1, finish: .dark, blank: true).overlay {
                                if x == 1, y == 0 {
                                    Circle().stroke(.white, lineWidth: 13).padding(-6).background { Circle().stroke(.white, lineWidth: 22).blur(radius: 26).opacity(0.7) }
                                }
                            }
                        }
                    }
                }
            }
        }
        .frame(width: s, height: s).clipShape(RoundedRectangle(cornerRadius: 186, style: .continuous))
        .overlay { RoundedRectangle(cornerRadius: 186, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.30), .white.opacity(0.06)], startPoint: .top, endPoint: .bottom), lineWidth: 3) }
        .padding(100)
    }
}
@main enum Icon { @MainActor static func main() {
    let r = ImageRenderer(content: AppIcon()); r.scale = 1
    try! NSBitmapImageRep(cgImage: r.cgImage!).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
} }
