import { Controller } from "@hotwired/stimulus"

// Backs up the live stream: while a question is pending, asks the server and
// swaps in the finished question. Polls back off so a long wait stays well
// under the guest throttle (30 requests a minute per link): every 3 seconds for
// the first 5 tries, every 6 seconds for the next 10, then every 10 seconds.
// 30 tries (225 seconds) outlast the 3-minute stale window
// (AskQuestion::STALE_AFTER), so by the time polling stops the server has
// answered or expired the question. A 429 waits 30 seconds before the next try.
// Stops as soon as the element is replaced by the stream, which disconnects
// the controller.
export default class extends Controller {
  static values = { url: String }
  static MAX_TRIES = 30
  static FAST_TRIES = 5
  static FAST_INTERVAL = 3000
  static MEDIUM_TRIES = 15
  static MEDIUM_INTERVAL = 6000
  static SLOW_INTERVAL = 10000
  static RATE_LIMITED_WAIT = 30000

  connect() {
    this.tries = 0
    this.schedule(this.intervalFor(0))
  }

  disconnect() {
    clearTimeout(this.timer)
  }

  intervalFor(tries) {
    const c = this.constructor
    if (tries < c.FAST_TRIES) return c.FAST_INTERVAL
    if (tries < c.MEDIUM_TRIES) return c.MEDIUM_INTERVAL
    return c.SLOW_INTERVAL
  }

  schedule(delay) {
    if (this.tries >= this.constructor.MAX_TRIES) return
    this.timer = setTimeout(() => this.poll(), delay)
  }

  async poll() {
    this.tries += 1
    let delay = this.intervalFor(this.tries)
    try {
      const response = await fetch(this.urlValue, { headers: { Accept: "text/html" }, credentials: "same-origin" })
      if (response.status === 200) {
        const html = await response.text()
        if (this.element.isConnected) this.element.outerHTML = html
        return
      }
      if (response.status === 404) return
      if (response.status === 429) delay = this.constructor.RATE_LIMITED_WAIT
    } catch (_error) {
      // Network blip: try again on the next tick.
    }
    if (this.element.isConnected) this.schedule(delay)
  }
}
