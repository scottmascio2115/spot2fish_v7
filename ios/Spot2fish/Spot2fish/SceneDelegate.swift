import HotwireNative
import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    private let navigatorDelegate = AppNavigatorDelegate()
    private lazy var tabBarController = HotwireTabBarController(navigatorDelegate: navigatorDelegate)
    private let tabs = HotwireTab.all

    // Login/logout happen inside one tab's webview; the others keep showing
    // pre-change pages. Bump a generation on every auth change and lazily
    // re-route a tab to its root when it's selected with an outdated one.
    private var authGeneration = 0
    private var tabGenerations: [Int] = []

    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let windowScene = scene as? UIWindowScene else { return }

        window = UIWindow(windowScene: windowScene)
        window?.rootViewController = tabBarController
        window?.makeKeyAndVisible()

        #if DEBUG
        // Unit-test host: don't load tabs (no network, no Rails server needed).
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }
        #endif

        tabGenerations = Array(repeating: 0, count: tabs.count)
        tabBarController.delegate = self
        SessionMonitor.shared.onAuthChange = { [weak self] in
            self?.authStateChanged()
        }

        #if DEBUG
        if UITestNetworkIsolation.isEnabled {
            UITestNetworkIsolation.prepare(allowing: AppConfig.baseURL) { [weak self] in
                guard let self else { return }
                self.tabBarController.load(self.tabs)
            }
            return
        }
        #endif

        tabBarController.load(tabs)
    }

    private func authStateChanged() {
        authGeneration += 1
        // The tab that reported the change is already showing the right thing.
        if tabGenerations.indices.contains(tabBarController.selectedIndex) {
            tabGenerations[tabBarController.selectedIndex] = authGeneration
        }
    }

    private func refreshSelectedTabIfStale() {
        let index = tabBarController.selectedIndex
        guard tabGenerations.indices.contains(index),
              tabGenerations[index] != authGeneration
        else { return }

        tabGenerations[index] = authGeneration
        tabBarController.activeNavigator.route(tabs[index].url)
    }

    /// Universal links (spot2fish.com content URLs from Mail/Messages/etc.).
    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = userActivity.webpageURL
        else { return }

        route(url)
    }

    /// Deep-link entry point (push-notification taps, universal links):
    /// routes the URL on whichever tab is active.
    func route(_ url: URL) {
        tabBarController.activeNavigator.route(url)
    }
}

extension SceneDelegate: UITabBarControllerDelegate {
    func tabBarController(_ tabBarController: UITabBarController, didSelect viewController: UIViewController) {
        refreshSelectedTabIfStale()
    }
}

extension HotwireTab {
    static var all: [HotwireTab] {
        [
            HotwireTab(
                title: "Feed",
                image: UIImage(systemName: "text.bubble")!,
                url: AppConfig.baseURL.appendingPathComponent("feed")
            ),
            HotwireTab(
                title: "Discover",
                image: UIImage(systemName: "safari")!,
                url: AppConfig.baseURL.appendingPathComponent("discover")
            ),
            HotwireTab(
                title: "Spots",
                image: UIImage(systemName: "mappin.and.ellipse")!,
                url: AppConfig.baseURL.appendingPathComponent("spots")
            ),
            HotwireTab(
                title: "Skipper",
                image: UIImage(systemName: "sparkles")!,
                url: AppConfig.baseURL.appendingPathComponent("ai/fishing_guide")
            ),
            HotwireTab(
                title: "More",
                image: UIImage(systemName: "ellipsis")!,
                url: AppConfig.baseURL.appendingPathComponent("menu")
            )
        ]
    }
}
