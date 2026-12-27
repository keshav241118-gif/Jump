// Your buttons, and where they're kept. Shared by the app and the widget.
import Foundation
import CoreGraphics

struct JumpButton: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case web, file }
    var id: String
    var name: String
    var glyph: String               // "meta", "letter:A" or an SF Symbol
    var a: [Float], b: [Float]      // its colour: `b` is the light around the key
    var kind: Kind
    var target: String              // web address, or path of an app, file or folder
    var match: [String] = []        // addresses that count as already being there
    var profile: String?            // Chrome's folder for the profile, like "Profile 2"
    var profileName: String?
    var locked: Bool?               // asks for a fingerprint first

    var link: URL { URL(string: "jump://run/\(id)")! }

    /// Is this tab the place the button goes to?
    func matches(_ address: String) -> Bool {
        guard let u = URL(string: address), let host = u.host()?.lowercased() else { return false }
        let here = Self.plain(host) + u.path()
        return (match.isEmpty ? [Self.key(target)] : match).contains { key in
            guard here.hasPrefix(key) else { return false }
            // "site.com/ads" mustn't match "site.com/adsense"
            let next = here.dropFirst(key.count).first
            return next == nil || next == "/" || key.hasSuffix("/")
        }
    }
    /// The same button with its lock on or off, and the little lock on its icon to match.
    func locking(_ on: Bool) -> JumpButton {
        var b = self; b.locked = on ? true : nil
        if on { if !glyph.contains("+") { b.glyph += "+lock.fill" } } else if glyph.hasSuffix("+lock.fill") { b.glyph = String(glyph.dropLast(10)) }
        return b
    }
    /// The locked button this address belongs to, if any, so nothing else in Jump opens it unasked.
    static func guarding(_ address: String, in all: [JumpButton]) -> JumpButton? {
        all.first { $0.locked == true && $0.kind == .web && $0.shields(address) }
    }
    /// Wider than `matches`: a whole locked site includes its other corners, however the address is written.
    private func shields(_ address: String) -> Bool {
        let a = address.hasPrefix("view-source:") ? String(address.dropFirst(12)) : address
        guard let host = URL(string: a)?.host()?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) else { return false }
        return matches(a) || (match.isEmpty ? [Self.key(target)] : match).contains { !$0.contains("/") && (host == $0 || host.hasSuffix("." + $0)) }
    }
    static func plain(_ host: String) -> String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
    static func key(_ address: String) -> String {
        guard let u = URL(string: address), let host = u.host()?.lowercased() else { return address }
        let path = u.path()
        return plain(host) + (path == "/" ? "" : path)
    }

    /// The button a new controller starts with.
    static let starter = JumpButton(
        id: "youtube", name: "YouTube", glyph: "youtube", a: [0.92, 0, 0.015], b: [1, 0.05, 0.03], kind: .web, target: "https://www.youtube.com/")
}

enum Shelf {
    /// The real home folder, even from inside the widget's sandbox.
    static var folder: URL = {
        let home = getpwuid(getuid()).flatMap { String(validatingUTF8: $0.pointee.pw_dir) } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/Jump")
    }()
    static var file: URL { folder.appendingPathComponent("buttons.json") }

    static func load() -> [JumpButton]? {
        guard let d = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode([JumpButton].self, from: d)
    }
    static func save(_ all: [JumpButton]) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try e.encode(all).write(to: file, options: .atomic)
    }
}
