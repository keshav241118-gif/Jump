// `Jump --rehearse <pid> <address> <log>`: runs the guard on a spare Chrome with a pretend finger, and writes down what happens.
// Your own Chrome and your real buttons aren't involved. SIGUSR1 is a matched finger, SIGUSR2 a cancelled one.
import Cocoa

enum Rehearsal {
    static func run(_ pid: pid_t, _ address: String, _ log: String) {
        let app = NSApplication.shared; app.setActivationPolicy(.accessory)
        FileManager.default.createFile(atPath: log, contents: nil)
        let f = FileHandle(forWritingAtPath: log)
        func say(_ s: String) { f?.write(Data(String(format: "%.3f %@\n", Date().timeIntervalSince1970, s).utf8)) }
        let g = Guard(), b = JumpButton(id: "instagram", name: "Instagram", glyph: "", a: [1, 0.22, 0.01], b: [0.42, 0.02, 0.8], kind: .web, target: address, locked: true)
        var reply: ((Lock.Answer) -> Void)?
        g.buttons = { [b] }; g.chrome = { pid }; g.ask = { _, r in say("asked"); reply = r }; g.leave = { say("leave \($0)") }
        var keep: [DispatchSourceSignal] = []
        for (s, a) in [(SIGUSR1, Lock.Answer.yes), (SIGUSR2, .no)] {
            signal(s, SIG_IGN)
            let d = DispatchSource.makeSignalSource(signal: s, queue: .main); d.setEventHandler { say("finger \(a)"); reply?(a); reply = nil }; d.resume(); keep.append(d)
        }
        var last = "", tick = 0
        let t = Timer(timeInterval: 0.01, repeats: true) { _ in
            let ws = Eyes.onScreen(), good = g.covers.filter { n, c in
                let me = CGWindowID(c.panel.windowNumber)
                return Eyes.sits(me, on: n, ws) && ws.first { $0.number == me }?.frame == ws.first { $0.number == n }?.frame
            }
            let now = "covered \(good.count) of \(g.covers.count), open \(g.isOpen(b.id)), chrome windows \(g.windowsSeen)"
            if now != last { last = now; say(now) }
            tick += 1
            if tick % 40 == 0, good.count != g.covers.count { say("  mine \(g.covers.map { "\($0.key) under \($0.value.panel.windowNumber) visible \($0.value.panel.isVisible) here \($0.value.panel.isOnActiveSpace) \($0.value.panel.frame)" }) all \(ws.prefix(5).map { "\($0.number):\($0.pid == pid ? "chrome" : $0.pid == getpid() ? "me" : "other") \($0.frame)" })") }
        }
        RunLoop.main.add(t, forMode: .common)
        let s = Timer(timeInterval: 5, repeats: true) { _ in say(String(format: "looks %d, %.2f ms each, nudges %d, silent %d", g.looks, g.spent / Double(max(1, g.looks)) * 1000, g.nudges, g.silent)) }
        RunLoop.main.add(s, forMode: .common)
        DispatchQueue.main.async { say("started, permission \(AXIsProcessTrusted()) \(Permission.tabs(ask: false) == true)"); g.start() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 90) { exit(0) }
        withExtendedLifetime((keep, g)) { app.run() }
    }
}
