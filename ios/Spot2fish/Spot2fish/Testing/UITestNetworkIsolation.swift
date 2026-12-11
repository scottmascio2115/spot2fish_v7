#if DEBUG
import Foundation
import WebKit

/// UI-test runs (`--uitest-reset`) load nothing but the Rails server under
/// test. The web layouts pull a render- and script-blocking stylesheet from a
/// third-party font host (plus a third-party script), so a webview that cannot
/// finish an HTTPS handshake inside the simulator never runs the JS bundle:
/// Turbo never boots, Hotwire Native never hears `pageLoaded`, and the tab sits
/// on the native spinner. That has nothing to do with what the suite checks,
/// so every request to another origin is refused up front (it fails at once
/// instead of hanging) with a WebKit content rule list.
enum UITestNetworkIsolation {
    static var isEnabled: Bool {
        ProcessInfo.processInfo.arguments.contains("--uitest-reset")
    }

    /// Compiled by `prepare`; attached to every webview made afterwards.
    private(set) static var ruleList: WKContentRuleList?

    /// Content-blocker rules: block everything, then exempt the server's own
    /// origin (scheme, host and port all have to match). WebKit's rule syntax
    /// is a regex subset with no alternation, hence the single character class
    /// after the origin (WebKit always sends at least "/" as the path).
    static func rulesJSON(allowing baseURL: URL) -> String {
        var origin = NSRegularExpression.escapedPattern(for: "\(baseURL.scheme ?? "http")://\(baseURL.host ?? "localhost")")
        if let port = baseURL.port {
            origin += ":\(port)"
        }
        let rules: [[String: Any]] = [
            ["trigger": ["url-filter": ".*"], "action": ["type": "block"]],
            ["trigger": ["url-filter": "^\(origin)[/?#]"], "action": ["type": "ignore-previous-rules"]]
        ]
        let data = try! JSONSerialization.data(withJSONObject: rules)
        return String(decoding: data, as: UTF8.self)
    }

    /// Compiles the rules, then calls `completion` on the main queue. Webviews
    /// must not start loading before that, or their first page escapes the rules.
    static func prepare(allowing baseURL: URL, completion: @escaping () -> Void) {
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "uitest-network-isolation",
            encodedContentRuleList: rulesJSON(allowing: baseURL)
        ) { compiled, error in
            DispatchQueue.main.async {
                if let error {
                    // Fail loudly: silently running without the rules brings
                    // back the hang this exists to prevent.
                    fatalError("UI-test network isolation rules did not compile: \(error)")
                }
                ruleList = compiled
                completion()
            }
        }
    }

    static func apply(to configuration: WKWebViewConfiguration) {
        guard let ruleList else { return }
        configuration.userContentController.add(ruleList)
    }
}
#endif
