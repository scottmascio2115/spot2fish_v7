import HotwireNative

/// Answers the web `bridge--push-token` controller with this device's APNs
/// token (prompting for notification permission on first ask). The web side
/// POSTs the token to /api/v1/device_tokens under the signed-in session.
final class PushTokenComponent: BridgeComponent {
    override class var name: String { "push-token" }

    override func onReceive(message: Message) {
        guard message.event == "register" else { return }

        PushTokenManager.shared.requestToken { [weak self] token in
            self?.reply(to: "register", with: TokenMessage(token: token))
        }
    }

    private struct TokenMessage: Encodable {
        let token: String?
    }
}
