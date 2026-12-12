import UIKit
import UserNotifications

/// Bridges the async APNs registration dance: the web side asks for a token,
/// we request notification permission, register with APNs, and hand the hex
/// token back to whoever asked. AppDelegate feeds in the registration
/// callbacks.
final class PushTokenManager {
    static let shared = PushTokenManager()

    /// Test seams: production defaults hit UNUserNotificationCenter and
    /// UIApplication; tests swap in stubs.
    var requestAuthorization: (@escaping (Bool) -> Void) -> Void = { completion in
        if PushTokenManager.skipsPermissionPrompt {
            completion(false)
            return
        }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            completion(granted)
        }
    }
    var registerForRemoteNotifications: () -> Void = {
        UIApplication.shared.registerForRemoteNotifications()
    }

    /// UI-test runs (`--uitest-reset`) never ask for notification permission.
    /// The prompt is a SpringBoard alert: it appears on the first signed-in
    /// page, outlives the app process, and swallows every tap until something
    /// dismisses it. No UI test covers push, so the web side is told "no
    /// token", exactly as when a person declines.
    static var skipsPermissionPrompt: Bool {
        #if DEBUG
        return UITestNetworkIsolation.isEnabled
        #else
        return false
        #endif
    }

    private(set) var token: String?
    private var pending: [(String?) -> Void] = []

    /// Direct init is for tests; production uses `shared`.
    init() {}

    func requestToken(completion: @escaping (String?) -> Void) {
        if let token {
            completion(token)
            return
        }

        pending.append(completion)

        requestAuthorization { granted in
            DispatchQueue.main.async {
                if granted {
                    self.registerForRemoteNotifications()
                } else {
                    self.resolve(with: nil)
                }
            }
        }
    }

    func didRegister(deviceToken: Data) {
        let hex = deviceToken.map { String(format: "%02x", $0) }.joined()
        token = hex
        resolve(with: hex)
    }

    func didFailToRegister() {
        resolve(with: nil)
    }

    private func resolve(with token: String?) {
        let callbacks = pending
        pending.removeAll()
        callbacks.forEach { $0(token) }
    }
}
