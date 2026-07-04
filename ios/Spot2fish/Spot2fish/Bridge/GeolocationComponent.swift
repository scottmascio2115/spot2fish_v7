import CoreLocation
import HotwireNative

/// Answers the web `bridge--geolocation` controller with a one-shot device
/// location (Discover / Public Spots "near me").
final class GeolocationComponent: BridgeComponent {
    override class var name: String { "geolocation" }

    private lazy var requester = LocationRequester()

    override func onReceive(message: Message) {
        guard message.event == "request" else { return }

        requester.request { [weak self] coordinate in
            let reply = LocationMessage(
                latitude: coordinate?.latitude,
                longitude: coordinate?.longitude
            )
            self?.reply(to: "request", with: reply)
        }
    }

    private struct LocationMessage: Encodable {
        let latitude: Double?
        let longitude: Double?
    }
}

/// One-shot CLLocationManager wrapper: requests when-in-use authorization if
/// needed, then delivers a single fix (or nil on denial/failure).
private final class LocationRequester: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var completion: ((CLLocationCoordinate2D?) -> Void)?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    func request(completion: @escaping (CLLocationCoordinate2D?) -> Void) {
        self.completion = completion

        switch manager.authorizationStatus {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        default:
            finish(with: nil)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard completion != nil else { return }

        switch manager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            manager.requestLocation()
        case .denied, .restricted:
            finish(with: nil)
        default:
            break
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        finish(with: locations.first?.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        finish(with: nil)
    }

    private func finish(with coordinate: CLLocationCoordinate2D?) {
        completion?(coordinate)
        completion = nil
    }
}
