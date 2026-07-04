import UIKit

/// App-wide native chrome styling.
///
/// The web app bar is hidden in the `:app` variant, so the native navigation
/// bar and tab bar carry the brand. Give both opaque backgrounds with matching
/// `scrollEdgeAppearance` so they read as solid (rather than translucent or
/// blank) as web content scrolls under them on iOS 16+, and tint them with the
/// brand accent.
enum Appearance {
    static func configure() {
        let accent = UIColor(named: "AccentColor")

        let navBar = UINavigationBarAppearance()
        navBar.configureWithDefaultBackground()
        UINavigationBar.appearance().tintColor = accent
        UINavigationBar.appearance().standardAppearance = navBar
        UINavigationBar.appearance().compactAppearance = navBar
        UINavigationBar.appearance().scrollEdgeAppearance = navBar

        let tabBar = UITabBarAppearance()
        tabBar.configureWithDefaultBackground()
        UITabBar.appearance().tintColor = accent
        UITabBar.appearance().standardAppearance = tabBar
        UITabBar.appearance().scrollEdgeAppearance = tabBar
    }
}
