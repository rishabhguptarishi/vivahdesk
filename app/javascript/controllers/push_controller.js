import { Controller } from "@hotwired/stimulus"

// "Remind me when events start": registers the service worker, asks for
// permission, subscribes with the VAPID key and tells the server. Stays hidden
// when the browser cannot do push or the server has no key.
export default class extends Controller {
  static targets = ["button", "status"]
  static values = { url: String, on: String, off: String, turnOn: String, blocked: String, error: String }

  connect() {
    this.key = document.querySelector("meta[name='vapid-public-key']")?.content
    if (!this.key || !("serviceWorker" in navigator) || !("PushManager" in window) || !("Notification" in window)) return
    this.element.hidden = false
    this.refresh()
  }

  async refresh() {
    if (Notification.permission === "denied") return this.show(this.turnOnValue, this.blockedValue, true)
    const subscription = await this.currentSubscription()
    if (subscription) this.show(this.offValue, this.onValue, false)
    else this.show(this.turnOnValue, "", false)
  }

  async toggle() {
    this.buttonTarget.disabled = true
    try {
      const subscription = await this.currentSubscription()
      if (subscription) await this.unsubscribe(subscription)
      else await this.subscribe()
    } catch {
      this.statusTarget.textContent = this.errorValue
    }
    await this.refresh()
  }

  async currentSubscription() {
    const registration = await navigator.serviceWorker.getRegistration("/")
    return registration ? registration.pushManager.getSubscription() : null
  }

  async subscribe() {
    const registration = await navigator.serviceWorker.register("/service-worker.js")
    await navigator.serviceWorker.ready
    if (await Notification.requestPermission() !== "granted") return
    const subscription = await registration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: this.decodeKey(this.key)
    })
    const response = await this.send("POST", subscription.toJSON())
    if (!response.ok) {
      await subscription.unsubscribe()
      throw new Error("subscribe failed")
    }
  }

  async unsubscribe(subscription) {
    await this.send("DELETE", { endpoint: subscription.endpoint })
    await subscription.unsubscribe()
  }

  send(method, body) {
    const token = document.querySelector("meta[name='csrf-token']")?.content
    return fetch(this.urlValue, {
      method,
      headers: { "Content-Type": "application/json", "X-CSRF-Token": token },
      credentials: "same-origin",
      body: JSON.stringify(body)
    })
  }

  show(label, status, disabled) {
    this.buttonTarget.textContent = label
    this.buttonTarget.disabled = disabled
    this.statusTarget.textContent = status
  }

  decodeKey(base64) {
    const padded = (base64 + "=".repeat((4 - base64.length % 4) % 4)).replace(/-/g, "+").replace(/_/g, "/")
    return Uint8Array.from(atob(padded), char => char.charCodeAt(0))
  }
}
