import Foundation

/// Tracks the auth state reported by each page load (via the `session`
/// bridge component). Login/logout happen inside ONE tab's webview; the other
/// tabs keep showing pre-change pages, so the scene refreshes them lazily
/// when the state flips.
final class SessionMonitor {
    static let shared = SessionMonitor()

    /// Fired when the signed-in state changes (not on the initial report).
    var onAuthChange: (() -> Void)?

    private(set) var signedIn: Bool?

    private init() {}

    func update(signedIn newValue: Bool) {
        let previous = signedIn
        signedIn = newValue
        if let previous, previous != newValue {
            onAuthChange?()
        }
    }
}
