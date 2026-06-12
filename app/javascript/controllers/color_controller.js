import { Controller } from "@hotwired/stimulus"

// Updates the spot color preview swatch. The palette comes from
// Spot::HEX_VALUES via data-color-hex-values-value so Ruby stays the
// single source of truth.
export default class extends Controller {
  static targets = ["colorPreview"];
  static values = { hexValues: Object };

  updateColor(event) {
    const hex = this.hexValuesValue[event.target.value];
    if (hex) this.colorPreviewTarget.style.backgroundColor = hex;
  }
}
