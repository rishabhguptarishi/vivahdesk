import { Controller } from "@hotwired/stimulus"

// A <details> dropdown that also closes on Escape and on a click outside it.
export default class extends Controller {
  connect() {
    this.outside = (event) => { if (!this.element.contains(event.target)) this.close() }
    this.escape = (event) => {
      if (event.key === "Escape" && this.element.open) {
        this.close()
        this.element.querySelector("summary")?.focus()
      }
    }
    document.addEventListener("click", this.outside)
    document.addEventListener("keydown", this.escape)
  }

  disconnect() {
    document.removeEventListener("click", this.outside)
    document.removeEventListener("keydown", this.escape)
  }

  close() {
    this.element.open = false
  }
}
