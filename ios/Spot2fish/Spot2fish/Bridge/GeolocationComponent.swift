import CoreLocation
import HotwireNative
import UIKit

/// Answers the web `bridge--geolocation` controller with a one-shot device
/// location. Two web callers read only the coordinates (Discover / Public
/// Spots "near me" via `locate`/`fill`); the `mark` action (quick spot) also
/// reads `status` to tell an authorization denial apart from a failed fix, and
/// can ask us to `openSettings` when the angler wants to fix that.
final class GeolocationComponent: BridgeComponent {
    override class var name: String { "geolocation" }

    private lazy var requester = LocationRequester()

    override func onReceive(message: Message) {
        switch message.event {
        case "request":
            handleRequest()
        case "openSettings":
            openSettings()
        default:
            break
        }
    }

    private func handleRequest() {
        requester.request { [weak self] outcome in
            self?.reply(to: "request", with: LocationMessage(outcome: outcome))
        }
    }

    /// Deep-link to Spot2fish's iOS Settings page so the angler can enable
    /// location, then come back and tap "Mark Spot" again. iOS routes this same
    /// URL for both a per-app denial and device-wide Location Services off.
    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

/// Result of a one-shot location request, mapped to the web contract:
/// - `.ok` — a fix (coordinates present).
/// - `.denied` — per-app permission is off (`.denied`/`.restricted`).
/// - `.unavailable` — services off, `didFailWithError`, or no fix in time.
enum LocationOutcome: Equatable {
    case ok(latitude: Double, longitude: Double)
    case denied
    case unavailable
}

/// Reply payload for `bridge--geolocation`. `status` lets the web `mark`
/// action branch (ok / denied / unavailable); `locate`/`fill` ignore it and
/// read only `latitude`/`longitude` (nil → silent re-enable, exactly as
/// before), so the shape stays backward compatible for all three callers.
struct LocationMessage: Encodable, Equatable {
    let status: String
    let latitude: Double?
    let longitude: Double?

    init(outcome: LocationOutcome) {
        switch outcome {
        case let .ok(latitude, longitude):
            self.status = "ok"
            self.latitude = latitude
            self.longitude = longitude
        case .denied:
            self.status = "denied"
            self.latitude = nil
            self.longitude = nil
        case .unavailable:
            self.status = "unavailable"
            self.latitude = nil
            self.longitude = nil
        }
    }
}

/// One-shot CLLocationManager wrapper: requests when-in-use authorization if
/// needed, then delivers a single `LocationOutcome` — a fix, a denial, or an
/// "unavailable" (failure, or a fix that never arrives within `fixTimeout`).
private final class LocationRequester: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var completion: ((LocationOutcome) -> Void)?
    private var timeout: DispatchWorkItem?
    private static let fixTimeout: TimeInterval = 15

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func request(completion: @escaping (LocationOutcome) -> Void) {
        self.completion = completion

        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            startFix()
        default:
            finish(with: .denied)
        }
    }

    private func startFix() {
        // Don't leave the web button spinning forever if a fix never lands.
        let work = DispatchWorkItem { [weak self] in self?.finish(with: .unavailable) }
        timeout = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fixTimeout, execute: work)
        manager.requestLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard completion != nil else { return }

        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            startFix()
        case .denied, .restricted:
            finish(with: .denied)
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let coordinate = locations.first?.coordinate {
            finish(with: .ok(latitude: coordinate.latitude, longitude: coordinate.longitude))
        } else {
            finish(with: .unavailable)
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(with: .unavailable)
    }

    private func finish(with outcome: LocationOutcome) {
        timeout?.cancel()
        timeout = nil
        completion?(outcome)
        completion = nil
    }
}
