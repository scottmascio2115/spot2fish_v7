import { Controller } from "@hotwired/stimulus"
import flatpickr from "flatpickr"

export default class extends Controller {
  static targets = ["element"];

  const options = {
    enableTime: true,
    minDate: "today",
    altInput: true,
    dateFormat: "Y-m-d H:i",
  };

  connect() {
    flatpickr(".start_date",options);
    flatpickr(".end_date", options);
  }
}
