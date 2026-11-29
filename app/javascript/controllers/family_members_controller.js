import { Controller } from "@hotwired/stimulus"

// The family response form. Everything works without JavaScript (one empty
// "add a person" row, travel fields always shown); this adds the polish:
// more rows on demand, member travel fields only when "travelling separately"
// is ticked, and the family sections only while the answer is "coming".
// New rows come from a <template> whose NEW_RECORD placeholder becomes a
// unique number.
export default class extends Controller {
  static targets = ["rows", "template", "addButton", "attendingOnly", "arrival", "response"]

  connect() {
    this.addButtonTarget.hidden = false
    this.rowsTarget.querySelectorAll("[data-member-row]").forEach((row) => this.syncTravel(row))
    this.syncResponse()
  }

  add(event) {
    event.preventDefault()
    const html = this.templateTarget.innerHTML.replaceAll("NEW_RECORD", Date.now().toString())
    this.rowsTarget.insertAdjacentHTML("beforeend", html)
    const rows = this.rowsTarget.querySelectorAll("[data-member-row]")
    const row = rows[rows.length - 1]
    this.syncTravel(row)
    row.querySelector("input[type=text]")?.focus()
  }

  remove(event) {
    event.preventDefault()
    event.target.closest("[data-member-row]").remove()
  }

  toggleTravel(event) {
    if (event.target.matches("[data-member-travel-toggle]")) this.syncTravel(event.target.closest("[data-member-row]"))
  }

  syncTravel(row) {
    const toggle = row.querySelector("[data-member-travel-toggle]")
    const fields = row.querySelector("[data-member-travel]")
    if (toggle && fields) fields.hidden = !toggle.checked
  }

  syncResponse() {
    const attending = this.responseTargets.some((radio) => radio.checked && radio.value === "attending")
    const declined = this.responseTargets.some((radio) => radio.checked && radio.value === "declined")
    this.attendingOnlyTarget.hidden = declined
    this.arrivalTargets.forEach((input) => { input.required = attending })
  }
}
