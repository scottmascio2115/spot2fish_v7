import Foundation

enum AppConfig {
    /// Rails server the shell points at. Debug builds target the local dev
    /// server; set the SPOT2FISH_BASE_URL scheme environment variable to test
    /// against a LAN IP or tunnel from a physical device.
    static var baseURL: URL {
        #if DEBUG
        return baseURL(from: ProcessInfo.processInfo.environment)
        #else
        return URL(string: "https://www.spot2fish.com")!
        #endif
    }

    #if DEBUG
    static func baseURL(from environment: [String: String]) -> URL {
        if let override = environment["SPOT2FISH_BASE_URL"],
           let url = URL(string: override), url.scheme != nil {
            return url
        }
        return URL(string: "http://localhost:3000")!
    }
    #endif

    static var pathConfigurationURL: URL {
        baseURL.appendingPathComponent("configurations/ios_v1.json")
    }
}
