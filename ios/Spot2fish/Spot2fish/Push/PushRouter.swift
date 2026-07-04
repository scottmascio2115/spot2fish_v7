import Foundation

/// Resolves the deep-link destination carried in a push-notification payload.
///
/// Kept pure and side-effect-free (no scene, no APNs) so the resolution rules
/// can be unit-tested. `AppDelegate` calls this on notification tap, then hands
/// the URL to `SceneDelegate.route(_:)`.
enum PushRouter {
    /// The app-relative (or absolute) `url` string in the APNs payload, resolved
    /// against `baseURL`. Returns nil when the key is missing, non-string, blank,
    /// or unparseable — callers should simply not route in that case.
    static func destinationURL(from userInfo: [AnyHashable: Any], baseURL: URL) -> URL? {
        guard let path = userInfo["url"] as? String,
              !path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let url = URL(string: path, relativeTo: baseURL)?.absoluteURL
        else { return nil }

        return url
    }
}
