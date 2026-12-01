import { Controller } from "@hotwired/stimulus"

// Puts the wedding's invite link on the clipboard. Sharing on WhatsApp is a
// plain link, so it needs no script.
export default class extends Controller {
  static targets = ["copy", "status"]
  static values = { link: String, copied: String, copyFailed: String }

  async copy(event) {
    event.preventDefault()
    const original = this.copyTarget.textContent
    try {
      await navigator.clipboard.writeText(this.linkValue)
      this.announce(this.copiedValue, original)
    } catch {
      this.announce(this.copyFailedValue, original)
    }
  }

  announce(message, original) {
    this.copyTarget.textContent = message
    this.statusTarget.textContent = message
    clearTimeout(this.timer)
    this.timer = setTimeout(() => {
      this.copyTarget.textContent = original
      this.statusTarget.textContent = ""
    }, 2000)
  }

  disconnect() { clearTimeout(this.timer) }
}
