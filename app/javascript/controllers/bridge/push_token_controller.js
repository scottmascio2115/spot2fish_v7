import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Rendered on the app-variant layout for signed-in users: asks the iOS shell
// for an APNs token (triggering the notification-permission prompt on first
// run) and registers it under the current session. The shell replies at most
// once per page; re-registering the same token is idempotent server-side.
export default class extends BridgeComponent {
  static component = "push-token"

  connect() {
    super.connect()
    this.send("register", {}, (message) => {
      const { token } = message.data
      if (token) this.register(token)
    })
  }

  register(token) {
    fetch("/api/v1/device_tokens", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": this.csrfToken,
      },
      body: JSON.stringify({ token }),
    })
  }

  get csrfToken() {
    return document.querySelector("meta[name='csrf-token']")?.content
  }
}
