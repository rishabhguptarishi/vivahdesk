import { Controller } from "@hotwired/stimulus"

// Row actions for sharing a household's link. "Send" records the share and opens
// WhatsApp; "Copy" puts the plain link on the clipboard.
export default class extends Controller {
  static targets = ["copy", "status"]
  static values = { markUrl: String, whatsappUrl: String, link: String, copied: String, copyFailed: String }

  // The request is sent first, then the tab opens in the same tick: browsers only
  // allow window.open during the click, so it must not wait for the response.
  // The Turbo Stream reply refreshes the row's "Shared" status.
  send(event) {
    event.preventDefault()
    const token = document.querySelector("meta[name='csrf-token']")?.content
    fetch(this.markUrlValue, {
      method: "POST",
      headers: { "X-CSRF-Token": token, Accept: "text/vnd.turbo-stream.html" },
      credentials: "same-origin"
    }).then(response => response.ok ? response.text() : null)
      .then(html => { if (html) window.Turbo?.renderStreamMessage(html) })
    window.open(this.whatsappUrlValue, "_blank", "noopener")
  }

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
