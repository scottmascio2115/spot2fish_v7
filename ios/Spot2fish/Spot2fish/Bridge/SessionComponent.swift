import HotwireNative

/// Receives the per-page signed-in report from the web `bridge--session`
/// controller and feeds it to SessionMonitor.
final class SessionComponent: BridgeComponent {
    override class var name: String { "session" }

    override func onReceive(message: Message) {
        guard message.event == "update",
              let data: UpdateMessage = message.data()
        else { return }

        SessionMonitor.shared.update(signedIn: data.signedIn)
    }

    private struct UpdateMessage: Decodable {
        let signedIn: Bool
    }
}
