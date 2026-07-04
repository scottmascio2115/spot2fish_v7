import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Rendered on every app-variant page: reports whether this page was served
// signed-in. The iOS shell watches for changes (login/logout happen in ONE
// tab's webview) and refreshes the other tabs, which would otherwise keep
// showing pre-auth-change pages. Only loads inside the app.
export default class extends BridgeComponent {
  static component = "session"
  static values = { signedIn: Boolean }

  connect() {
    super.connect()
    this.send("update", { signedIn: this.signedInValue })
  }
}
