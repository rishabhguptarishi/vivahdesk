import { Controller } from "@hotwired/stimulus"

// Counts a server-rendered whole number up from zero. The real number is in the
// HTML, so without JavaScript (or with reduced motion) it simply shows.
export default class extends Controller {
  connect() {
    this.element.dataset.value ??= this.element.textContent.trim()
    const target = Number(this.element.dataset.value)
    if (!Number.isInteger(target) || target <= 0) return
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) return
    const start = performance.now()
    const tick = (now) => {
      const progress = Math.min((now - start) / 1400, 1)
      this.element.textContent = Math.round(target * (1 - Math.pow(1 - progress, 3)))
      if (progress < 1) this.frame = requestAnimationFrame(tick)
    }
    this.frame = requestAnimationFrame(tick)
  }

  disconnect() {
    cancelAnimationFrame(this.frame)
  }
}
