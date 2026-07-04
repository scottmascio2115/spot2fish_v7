import UIKit

/// App-wide native chrome styling.
///
/// The web app bar is hidden in the `:app` variant, so the native navigation
/// bar and tab bar carry the brand. Give both OPAQUE backgrounds with matching
/// `scrollEdgeAppearance` so they read as solid and, crucially, so UIKit lays
/// the webview out *below* them (opaque bars are excluded from a controller's
/// extended layout). `configureWithDefaultBackground()` is translucent, which
/// let web content slide under the bar — hiding the top of the page behind the
/// nav bar until you overscroll. Tint them with the brand accent.
enum Appearance {
    static func configure() {
        let accent = UIColor(named: "AccentColor")

        let navBar = UINavigationBarAppearance()
        navBar.configureWithOpaqueBackground()
        UINavigationBar.appearance().tintColor = accent
        UINavigationBar.appearance().standardAppearance = navBar
        UINavigationBar.appearance().compactAppearance = navBar
        UINavigationBar.appearance().scrollEdgeAppearance = navBar

        let tabBar = UITabBarAppearance()
        tabBar.configureWithOpaqueBackground()
        UITabBar.appearance().tintColor = accent
        UITabBar.appearance().standardAppearance = tabBar
        UITabBar.appearance().scrollEdgeAppearance = tabBar
    }
}
