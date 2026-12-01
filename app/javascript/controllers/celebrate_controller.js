import { Controller } from "@hotwired/stimulus"

// A short burst of gold confetti when a family's reply is saved.
export default class extends Controller {
  connect() {
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) return
    const layer = document.createElement("div")
    layer.className = "confetti"
    layer.setAttribute("aria-hidden", "true")
    const colours = ["#d6ae60", "#f3d78f", "#c0283f", "#e8a33d"]
    for (let i = 0; i < 36; i++) {
      const bit = document.createElement("i")
      const angle = Math.random() * Math.PI * 2
      const distance = 140 + Math.random() * 220
      bit.style.setProperty("--x", `${Math.cos(angle) * distance}px`)
      bit.style.setProperty("--y", `${Math.sin(angle) * distance - 80}px`)
      bit.style.setProperty("--c", colours[i % colours.length])
      bit.style.animationDelay = `${Math.random() * 0.15}s`
      layer.appendChild(bit)
    }
    document.body.appendChild(layer)
    this.timer = setTimeout(() => layer.remove(), 1800)
  }

  disconnect() {
    clearTimeout(this.timer)
  }
}
