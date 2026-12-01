import { Controller } from "@hotwired/stimulus"

// Flips <html> between theme-night and theme-day and remembers the choice for a year.
export default class extends Controller {
  toggle() {
    const root = document.documentElement
    const day = !root.classList.contains("theme-day")
    root.classList.toggle("theme-day", day)
    root.classList.toggle("theme-night", !day)
    document.cookie = `vd_theme=${day ? "day" : "night"}; path=/; max-age=31536000; samesite=lax`
    const meta = document.querySelector('meta[name="theme-color"]')
    if (meta) meta.content = day ? "#fbf6ee" : "#0d0b0a"
  }
}
