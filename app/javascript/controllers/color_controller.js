import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  connect() {
    console.log('from color controller');
  };

  updateColor(event, previewId) {
    console.log('from update color');
    const colorInput = event.target;
    const colorPreview = document.getElementById(previewId);
    colorPreview.style.backgroundColor = colorInput.value;
  };
}
