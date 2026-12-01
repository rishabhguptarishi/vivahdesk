import { Controller } from "@hotwired/stimulus"

// Event stories: one card per event in a horizontal snap track.
// Plays itself while on screen; any touch, scroll or key stops autoplay for good.
// A tap on the card (not on a link or button) moves to the next event.
export default class extends Controller {
  static targets = ["track", "slide", "bar"]
  static values = { duration: { type: Number, default: 6000 } }

  connect() {
    this.index = 0
    this.autoplay = this.slideTargets.length > 1 && !matchMedia("(prefers-reduced-motion: reduce)").matches
    this.stop = this.stop.bind(this)
    for (const type of ["pointerdown", "wheel", "keydown", "focusin"]) this.element.addEventListener(type, this.stop, { passive: true })
    this.observer = new IntersectionObserver(([entry]) => { this.visible = entry.isIntersecting; this.restart() }, { threshold: 0.5 })
    this.observer.observe(this.element)
    this.paint(0)
  }

  disconnect() {
    this.observer?.disconnect()
    cancelAnimationFrame(this.frame)
  }

  stop() {
    this.autoplay = false
    cancelAnimationFrame(this.frame)
    this.paint(1)
  }

  restart() {
    cancelAnimationFrame(this.frame)
    if (!this.autoplay || !this.visible) return
    const start = performance.now()
    const tick = (now) => {
      const progress = Math.min((now - start) / this.durationValue, 1)
      this.paint(progress)
      if (progress < 1) this.frame = requestAnimationFrame(tick)
      else { this.show((this.index + 1) % this.slideTargets.length); this.restart() }
    }
    this.frame = requestAnimationFrame(tick)
  }

  tap(event) {
    if (event.target.closest("a, button, summary, input, select, textarea")) return
    this.stop()
    this.show((this.index + 1) % this.slideTargets.length)
  }

  goTo(event) {
    this.stop()
    this.show(Number(event.currentTarget.dataset.index))
  }

  show(index) {
    this.index = index
    const slide = this.slideTargets[index]
    this.trackTarget.scrollBy({ left: slide.offsetLeft - this.trackTarget.scrollLeft, behavior: "smooth" })
    this.paint(this.autoplay ? 0 : 1)
  }

  scrolled() {
    const track = this.trackTarget
    const index = Math.round(track.scrollLeft / (track.clientWidth || 1))
    if (index !== this.index && index < this.slideTargets.length) {
      this.index = index
      this.paint(this.autoplay ? 0 : 1)
    }
  }

  paint(progress) {
    this.barTargets.forEach((bar, i) => {
      bar.style.width = i < this.index ? "100%" : i === this.index ? `${progress * 100}%` : "0"
    })
  }
}
