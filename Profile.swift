// Chrome's profiles, as Chrome itself lists them.
import Foundation

struct Profile: Codable, Equatable {
    var folder: String, name: String
    var titles: [String]?           // what Chrome's menu may call it
    var order: Int?
    var menuTitles: [String] { titles ?? [name] }
    var shown: String { titles.flatMap { $0.count > 1 ? $0[1] : nil } ?? name }

    /// The profiles in Chrome's own "Local State" file. Nil if it can't be read.
    static func read(_ file: URL) -> [Profile]? {
        guard let d = try? Data(contentsOf: file), let root = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let section = root["profile"] as? [String: Any], let info = section["info_cache"] as? [String: [String: Any]] else { return nil }
        let order = section["profiles_order"] as? [String] ?? []
        return info.sorted { $0.key < $1.key }.map { folder, v in
            let name = v["name"] as? String ?? folder
            // Chrome lists a signed-in profile as its name, the account's name, or "account (name)".
            let account = ["gaia_name", "gaia_given_name"].compactMap { v[$0] as? String }.filter { !$0.isEmpty }
            return Profile(folder: folder, name: name, titles: [name] + account + account.map { "\($0) (\(name))" }, order: order.firstIndex(of: folder))
        }
    }
    /// With a single profile there's nothing to tell apart, so none is saved and buttons use any window.
    static func save(from: String, to: String) -> Bool {
        guard let found = read(URL(fileURLWithPath: from)), let d = try? JSONEncoder().encode(found.count > 1 ? found : []) else { return false }
        return (try? d.write(to: URL(fileURLWithPath: to), options: .atomic)) != nil
    }
}
