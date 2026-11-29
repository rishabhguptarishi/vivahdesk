import { Controller } from "@hotwired/stimulus"

// Add and remove guest rows in the household form. New rows come from a
// <template> whose NEW_RECORD placeholder becomes a unique index. Saved rows
// are hidden and flagged with _destroy so the server deletes them.
export default class extends Controller {
  static targets = ["rows", "template"]

  add(event) {
    event.preventDefault()
    const html = this.templateTarget.innerHTML.replaceAll("NEW_RECORD", Date.now().toString())
    this.rowsTarget.insertAdjacentHTML("beforeend", html)
    const rows = this.rowsTarget.querySelectorAll("[data-guest-row]")
    rows[rows.length - 1].querySelector("input[type=text]")?.focus()
  }

  remove(event) {
    event.preventDefault()
    const row = event.target.closest("[data-guest-row]")
    const persisted = row.querySelector("input[name$='[id]']")
    if (persisted) {
      row.querySelector("input[name$='[_destroy]']").value = "1"
      row.hidden = true
    } else {
      row.remove()
    }
  }
}
