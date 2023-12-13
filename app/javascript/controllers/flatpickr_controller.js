import { Controller } from "@hotwired/stimulus"
import flatpickr from "flatpickr"

export default class extends Controller {
  static targets = ["element"];

  connect() {
    flatpickr(".start_date", {
      enableTime: true,
      minDate: "today",
      altInput: true,
      minDate: "today",
      dateFormat: "Y-m-d H:i"});
    flatpickr(".end_date", {
      enableTime: true,
      minDate: "today",
      altInput: true,
      minDate: "today",
      dateFormat: "Y-m-d H:i"});
  }
}
