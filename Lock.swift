// The fingerprint lock. Anything but a matched finger means the button stays shut.
import LocalAuthentication

enum Lock {
    enum Answer: Equatable { case yes, no, unable(String) }
    static var fresh: () -> LAContext = { LAContext() }        // tests hand in a pretend one
    private static var asking: LAContext?

    /// Fingerprint only: no password button, and an earlier match is never reused. Call on the main thread.
    /// `beside` gets the chance to show the prompt in Jump's own card. If macOS won't have it there, its usual window asks instead.
    static func ask(_ name: String, to what: String, beside: ((LAContext) -> Void)? = nil, then: @escaping (Answer) -> Void) {
        asking?.invalidate()                                    // a new click replaces an unanswered one
        let c = fresh()
        c.localizedFallbackTitle = ""
        c.touchIDAuthenticationAllowableReuseDuration = 0
        asking = c
        beside?(c)
        c.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: what) { ok, e in
            DispatchQueue.main.async {
                let current = asking === c
                if current { asking = nil }
                if ok, current { then(.yes); return }
                if current, beside != nil, let e = (e as? LAError)?.code, [.notInteractive, .invalidContext].contains(e) { ask(name, to: what, then: then); return }
                then(ok ? .no : answer(e, name))
            }
        }
    }
    static func cancel() { asking?.invalidate() }
    static func ask(_ name: String, then: @escaping (Answer) -> Void) { ask(name, to: "open \(name)", then: then) }
    private static func answer(_ e: Error?, _ name: String) -> Answer {
        switch (e as? LAError)?.code {
        case .biometryLockout: .unable("Too many tries, so \(name) stays locked. Lock your Mac, unlock it with your password, then try again.")
        case .biometryNotEnrolled: .unable("\(name) stays locked. Add your fingerprint in System Settings, Touch ID & Password.")
        case .biometryNotAvailable, .biometryDisconnected, .biometryNotPaired: .unable("\(name) stays locked, because Touch ID can't be used right now. If the lid is closed, open it.")
        default: .no
        }
    }
    static var ready: Bool { LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil) }
}
