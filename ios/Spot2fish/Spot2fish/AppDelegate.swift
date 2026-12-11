import HotwireNative
import UIKit
import UserNotifications
import WebKit

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        Appearance.configure()
        configureHotwire()
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    // MARK: - APNs registration (driven by PushTokenComponent via PushTokenManager)

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        PushTokenManager.shared.didRegister(deviceToken: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        PushTokenManager.shared.didFailToRegister()
    }

    private func configureHotwire() {
        // Bundled rules ship as a fallback; the server copy
        // (/configurations/ios_v1.json) wins once fetched.
        Hotwire.loadPathConfiguration(from: [
            .file(Bundle.main.url(forResource: "path-configuration", withExtension: "json")!),
            .server(AppConfig.pathConfigurationURL)
        ])

        // Keeps the default "Turbo Native" UA marker that Rails keys the
        // :app variant off of, prefixed with an identifiable client string.
        Hotwire.config.applicationUserAgentPrefix = "Spot2Fish iOS/1.0;"
        Hotwire.config.backButtonDisplayMode = .minimal

        // Advertised to the web side via the UA's "bridge-components: [...]"
        // list, which gates the matching bridge--* Stimulus controllers.
        Hotwire.registerBridgeComponents([
            GeolocationComponent.self,
            MapPickerComponent.self,
            PhotoPickerComponent.self,
            PushTokenComponent.self,
            SessionComponent.self
        ])

        #if DEBUG
        Hotwire.config.debugLoggingEnabled = true

        // UI tests launch with --uitest-reset: back every webview with an
        // ephemeral data store so each run starts signed out, with no
        // cookie-wipe races and no pollution of the developer's session, and
        // keep it off every origin but the server under test (see
        // UITestNetworkIsolation; SceneDelegate holds the tabs back until the
        // rules are compiled).
        if UITestNetworkIsolation.isEnabled {
            let ephemeralStore = WKWebsiteDataStore.nonPersistent()
            Hotwire.config.makeCustomWebView = { configuration in
                configuration.websiteDataStore = ephemeralStore
                UITestNetworkIsolation.apply(to: configuration)
                return WKWebView(frame: .zero, configuration: configuration)
            }
        }
        #endif
    }
}

extension AppDelegate: UNUserNotificationCenterDelegate {
    /// Show pushes as banners even while the app is foregrounded.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }

    /// Tapping a push deep-links to the app-relative `url` in its payload.
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        defer { completionHandler() }

        guard let url = PushRouter.destinationURL(
            from: response.notification.request.content.userInfo,
            baseURL: AppConfig.baseURL
        ) else { return }

        let sceneDelegate = UIApplication.shared.connectedScenes
            .compactMap { $0.delegate as? SceneDelegate }
            .first
        sceneDelegate?.route(url)
    }
}
