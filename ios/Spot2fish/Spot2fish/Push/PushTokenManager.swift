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
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            completion(granted)
        }
    }
    var registerForRemoteNotifications: () -> Void = {
        UIApplication.shared.registerForRemoteNotifications()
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
