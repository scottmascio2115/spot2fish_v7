import { BridgeComponent } from "@hotwired/hotwire-native-bridge"

// Native camera / photo-library picker for the iOS shell. Attached to the
// "Photo" label that wraps a hidden file input (catch form, feed composer,
// avatar editor): intercepts the tap, asks the shell for a picture, and
// injects the reply into the file input so the existing file-preview
// controller and multipart form submit work unchanged. Only loads inside the
// app (BridgeComponent.shouldLoad); on web the label opens the OS picker.
export default class extends BridgeComponent {
  static component = "photo-picker"

  pick(event) {
    event.preventDefault()
    this.send("pick", {}, (message) => this.inject(message.data))
  }

  inject({ data, filename, type } = {}) {
    const input = this.fileInput
    if (!data || !input) return

    const file = new File([this.decode(data)], filename || "photo.jpg", {
      type: type || "image/jpeg",
    })
    const transfer = new DataTransfer()
    transfer.items.add(file)
    input.files = transfer.files
    input.dispatchEvent(new Event("change", { bubbles: true }))
  }

  decode(base64) {
    const bytes = atob(base64)
    const array = new Uint8Array(bytes.length)
    for (let i = 0; i < bytes.length; i++) array[i] = bytes.charCodeAt(i)
    return array
  }

  get fileInput() {
    return this.element.querySelector("input[type='file']")
  }
}
