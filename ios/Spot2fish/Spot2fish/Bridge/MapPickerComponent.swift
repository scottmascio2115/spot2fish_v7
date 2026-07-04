import HotwireNative
import MapKit
import UIKit

/// Presents the native MapKit location picker for the spot form and replies
/// with the chosen coordinates, which the web `bridge--map-picker` controller
/// writes into the form's lat/long fields.
final class MapPickerComponent: BridgeComponent {
    override class var name: String { "map-picker" }

    private var viewController: UIViewController? {
        delegate?.destination as? UIViewController
    }

    override func onReceive(message: Message) {
        guard message.event == "pick" else { return }

        let coordinates: PickMessage? = message.data()
        presentPicker(startingAt: coordinates?.coordinate)
    }

    private func presentPicker(startingAt coordinate: CLLocationCoordinate2D?) {
        let picker = MapPickerViewController()
        picker.initialCoordinate = coordinate
        picker.onPick = { [weak self] picked in
            let reply = PickMessage(latitude: picked?.latitude, longitude: picked?.longitude)
            self?.reply(to: "pick", with: reply)
        }

        let navigation = UINavigationController(rootViewController: picker)
        // .overFullScreen (not .fullScreen): still visually full-screen, but keeps
        // the presenting web page in the hierarchy. .fullScreen removes it, which
        // makes Hotwire deactivate + re-render /spots/new on return — wiping the
        // Stimulus controller (and its pending bridge callback) so the picked
        // coordinates never reach the form. Keep the web page alive underneath.
        navigation.modalPresentationStyle = .overFullScreen
        viewController?.present(navigation, animated: true)
    }

    private struct PickMessage: Codable {
        let latitude: Double?
        let longitude: Double?

        var coordinate: CLLocationCoordinate2D? {
            guard let latitude, let longitude else { return nil }
            return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        }
    }
}
