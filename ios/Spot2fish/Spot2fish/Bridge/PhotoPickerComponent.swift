import HotwireNative
import PhotosUI
import UIKit

/// Native camera / photo-library picker. The web `bridge--photo-picker`
/// controller intercepts the form's "Photo" button; this component shows a
/// source chooser, downsizes the pick to ~2048px JPEG (keeps multipart
/// payloads around a megabyte and sidesteps HEIC), and replies with base64
/// that the web side injects back into the file input.
final class PhotoPickerComponent: BridgeComponent {
    override class var name: String { "photo-picker" }

    private static let maxDimension: CGFloat = 2048
    private static let jpegQuality: CGFloat = 0.8

    private var viewController: UIViewController? {
        delegate?.destination as? UIViewController
    }

    // Presentation delegates are weakly referenced by the pickers; keep them
    // alive for the duration of the pick.
    private var cameraDelegate: CameraDelegate?
    private var libraryDelegate: LibraryDelegate?

    override func onReceive(message: Message) {
        guard message.event == "pick" else { return }
        presentSourceChooser()
    }

    private func presentSourceChooser() {
        let sheet = UIAlertController(title: "Add a Photo", message: nil, preferredStyle: .actionSheet)

        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            sheet.addAction(UIAlertAction(title: "Take Photo", style: .default) { [weak self] _ in
                self?.presentCamera()
            })
        }
        sheet.addAction(UIAlertAction(title: "Choose from Library", style: .default) { [weak self] _ in
            self?.presentLibrary()
        })
        sheet.addAction(UIAlertAction(title: "Cancel", style: .cancel) { [weak self] _ in
            self?.replyEmpty()
        })

        viewController?.present(sheet, animated: true)
    }

    private func presentCamera() {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        // .overFullScreen keeps the presenting web page alive underneath so the
        // reply (base64 photo) reaches its bridge callback. .fullScreen removes
        // the web page's view, forcing a re-render on return that wipes the
        // pending callback — see MapPickerComponent for the same fix.
        picker.modalPresentationStyle = .overFullScreen
        cameraDelegate = CameraDelegate { [weak self] image in
            self?.finish(with: image)
        }
        picker.delegate = cameraDelegate
        viewController?.present(picker, animated: true)
    }

    private func presentLibrary() {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1

        let picker = PHPickerViewController(configuration: configuration)
        libraryDelegate = LibraryDelegate { [weak self] image in
            self?.finish(with: image)
        }
        picker.delegate = libraryDelegate
        viewController?.present(picker, animated: true)
    }

    private func finish(with image: UIImage?) {
        cameraDelegate = nil
        libraryDelegate = nil

        guard let image,
              let jpeg = image.downscaled(to: Self.maxDimension).jpegData(compressionQuality: Self.jpegQuality)
        else {
            replyEmpty()
            return
        }

        UINotificationFeedbackGenerator().notificationOccurred(.success)

        let reply = PhotoMessage(
            data: jpeg.base64EncodedString(),
            filename: "photo.jpg",
            type: "image/jpeg"
        )
        self.reply(to: "pick", with: reply)
    }

    private func replyEmpty() {
        reply(to: "pick", with: PhotoMessage(data: nil, filename: nil, type: nil))
    }

    private struct PhotoMessage: Encodable {
        let data: String?
        let filename: String?
        let type: String?
    }
}

private final class CameraDelegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    private let completion: (UIImage?) -> Void

    init(completion: @escaping (UIImage?) -> Void) {
        self.completion = completion
    }

    func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        picker.dismiss(animated: true)
        completion(info[.originalImage] as? UIImage)
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true)
        completion(nil)
    }
}

private final class LibraryDelegate: NSObject, PHPickerViewControllerDelegate {
    private let completion: (UIImage?) -> Void

    init(completion: @escaping (UIImage?) -> Void) {
        self.completion = completion
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)

        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else {
            completion(nil)
            return
        }

        provider.loadObject(ofClass: UIImage.self) { [completion] object, _ in
            DispatchQueue.main.async {
                completion(object as? UIImage)
            }
        }
    }
}
