import { Controller } from "@hotwired/stimulus"

// Adds Google Places autocomplete above an address text area. Every step is
// guarded: if Maps never loads or anything throws, the plain field keeps working.
export default class extends Controller {
  static targets = ["address", "placeId"]
  static values = { label: String }

  connect() {
    this.clearPlaceId = () => { if (this.hasPlaceIdTarget) this.placeIdTarget.value = "" }
    if (this.hasAddressTarget) this.addressTarget.addEventListener("input", this.clearPlaceId)

    // A Turbo cache snapshot may already contain a (dead) widget; drop it first.
    this.element.querySelectorAll("gmp-place-autocomplete").forEach((el) => el.remove())
    this.beforeCache = () => this.removeWidget()
    document.addEventListener("turbo:before-cache", this.beforeCache)

    this.ready = () => this.setup()
    if (window.google?.maps?.importLibrary) {
      this.setup()
    } else {
      window.addEventListener("place-search:ready", this.ready, { once: true })
    }
  }

  disconnect() {
    window.removeEventListener("place-search:ready", this.ready)
    if (this.hasAddressTarget) this.addressTarget.removeEventListener("input", this.clearPlaceId)
    document.removeEventListener("turbo:before-cache", this.beforeCache)
    this.removeWidget()
  }

  removeWidget() {
    this.widget?.remove()
    this.widget = null
  }

  async setup() {
    if (this.widget || !this.hasAddressTarget) return
    try {
      const { PlaceAutocompleteElement } = await window.google.maps.importLibrary("places")
      if (!PlaceAutocompleteElement || !this.element.isConnected || this.widget) return

      const widget = new PlaceAutocompleteElement({})
      if (this.labelValue) widget.setAttribute("aria-label", this.labelValue)
      widget.style.colorScheme = "inherit"
      widget.style.display = "block"
      widget.style.width = "100%"
      widget.style.marginTop = "0.25rem"
      widget.style.marginBottom = "0.5rem"
      widget.style.setProperty("--gmp-mat-color-surface", "var(--vd-surface-strong)")
      widget.style.setProperty("--gmp-mat-color-on-surface", "var(--vd-ink)")
      widget.style.setProperty("--gmp-mat-color-outline", "var(--vd-field)")
      widget.style.setProperty("--gmp-mat-color-primary", "var(--vd-accent)")
      widget.addEventListener("gmp-select", (event) => this.select(event))
      this.addressTarget.before(widget)
      this.widget = widget
    } catch (error) {
      console.warn("Place search unavailable", error)
    }
  }

  async select(event) {
    try {
      // The name comes from the suggestion itself and only the address is
      // fetched: displayName would bill the lookup at Google's Pro rate.
      const prediction = event.placePrediction
      const place = prediction.toPlace()
      await place.fetchFields({ fields: ["formattedAddress"] })
      const name = prediction.mainText?.text || ""
      const address = place.formattedAddress || ""
      const full = !name || address.startsWith(name) ? address : `${name}, ${address}`
      if (!full) return
      this.addressTarget.value = full
      if (this.hasPlaceIdTarget) this.placeIdTarget.value = place.id || prediction.placeId || ""
    } catch (error) {
      console.warn("Place lookup failed", error)
    }
  }
}
