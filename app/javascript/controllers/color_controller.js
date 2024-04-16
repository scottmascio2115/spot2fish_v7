import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = ["colorPreview"];

  updateColor(event) {
    const HEX_VALUES = {
      "Blue": '#3B71CA',
      "Gray": '#9FA6B2',
      "Green": '#14A44D',
      "Red": '#DC4C64',
      "Yellow": '#E4A11B',
      "Light Blue": '#54B4D3',
      "Light": '#dedde0',
      "Dark": '#050031'
    };

    const colorInput = event.target;
    const colorPreview = this.colorPreviewTarget;
    colorPreview.style.backgroundColor = HEX_VALUES[colorInput.value];
  }
}
