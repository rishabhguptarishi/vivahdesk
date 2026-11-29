// Shows reminder notifications pushed by the server. No caching.
self.addEventListener("push", (event) => {
  let data = {}
  try { data = event.data ? event.data.json() : {} } catch (_) { /* plain-text payload */ }
  event.waitUntil(
    self.registration.showNotification(data.title || "", {
      body: data.body || "",
      icon: "/icon.png",
      data: { url: (data.data && data.data.url) || "/" }
    })
  )
})

self.addEventListener("notificationclick", (event) => {
  event.notification.close()
  let target = new URL(event.notification.data.url, self.location.origin)
  if (target.origin !== self.location.origin) target = new URL("/", self.location.origin)
  target = target.href
  event.waitUntil(
    clients.matchAll({ type: "window", includeUncontrolled: true }).then((list) => {
      for (const client of list) {
        if (client.url === target && "focus" in client) return client.focus()
      }
      return clients.openWindow(target)
    })
  )
})
