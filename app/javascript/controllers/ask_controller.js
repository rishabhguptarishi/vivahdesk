import { Controller } from "@hotwired/stimulus"

// Clears the question box once a question has been accepted, and keeps it open.
export default class extends Controller {
  static targets = ["field"]

  reset(event) {
    if (event.detail.success) this.fieldTarget.value = ""
  }
}
