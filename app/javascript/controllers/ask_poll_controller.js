import { Controller } from "@hotwired/stimulus"

// Backs up the live stream: while a question is pending, asks the server every
// 3 seconds and swaps in the finished question. 70 tries (3.5 minutes) outlast
// the 3-minute stale window (AskQuestion::STALE_AFTER), so by the time polling
// stops the server has answered or expired the question. Stops as soon as the
// element is replaced by the stream, which disconnects the controller.
export default class extends Controller {
  static values = { url: String }
  static MAX_TRIES = 70
  static INTERVAL = 3000

  connect() {
    this.tries = 0
    this.schedule()
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  schedule() {
    if (this.tries >= this.constructor.MAX_TRIES) return
    this.timer = setTimeout(() => this.poll(), this.constructor.INTERVAL)
  }

  async poll() {
    this.tries += 1
    try {
      const response = await fetch(this.urlValue, { headers: { Accept: "text/html" }, credentials: "same-origin" })
      if (response.status === 200) {
        const html = await response.text()
        if (this.element.isConnected) this.element.outerHTML = html
        return
      }
      if (response.status === 404) return
    } catch (_error) {
      // Network blip: try again on the next tick.
    }
    if (this.element.isConnected) this.schedule()
  }
}
