import { Controller } from "@hotwired/stimulus"
import flatpickr from "flatpickr"

export default class extends Controller {
  static targets = ["element"];

  connect() {
    const pickers = [this.picker(".start_date"), this.picker(".end_date")].flat()
    // On phones flatpickr swaps in a native input and gives it tabindex="1",
    // which jumps it ahead of everything else in the tab order.
    pickers.forEach((picker) => { if (picker?.mobileInput) picker.mobileInput.tabIndex = 0 })
  }

  picker(selector) {
    return flatpickr(selector, {
      enableTime: true,
      minDate: "today",
      altInput: true,
      dateFormat: "Y-m-d H:i"});
  }
}
