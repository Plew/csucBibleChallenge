// Minimal service worker for PWA installability and Web Push notifications.
// Version: 2.2.0
// Uses network-first strategy — Turbo handles navigation caching.

self.addEventListener("install", (event) => {
  self.skipWaiting()
})

self.addEventListener("activate", (event) => {
  event.waitUntil(self.clients.claim())
})

// Listen for incoming Web Push notifications from Rails (WebPush gem)
self.addEventListener("push", (event) => {
  let title = "And God Said"
  let options = {
    body: "You have a new update.",
    icon: "/icons/icon-192x192.png?v=3",
    badge: "/icons/icon-48x48.png?v=3",
    vibrate: [100, 50, 100],
    data: { path: "/reading" }
  }

  if (event.data) {
    try {
      const payload = event.data.json()
      if (payload && typeof payload === "object") {
        if (payload.title) title = payload.title
        if (payload.options) {
          options = Object.assign({}, options, payload.options)
        } else if (payload.body) {
          options.body = payload.body
        }
      }
    } catch (e) {
      try {
        options.body = event.data.text()
      } catch (textErr) {}
    }
  }

  event.waitUntil(self.registration.showNotification(title, options))
})

// Automatically re-subscribe if the browser rotates push keys/endpoints.
// The next page load will sync the refreshed endpoint to Rails with a valid CSRF token.
self.addEventListener("pushsubscriptionchange", (event) => {
  const applicationServerKey = event.oldSubscription?.options?.applicationServerKey
  if (!applicationServerKey) return

  event.waitUntil(
    self.registration.pushManager.subscribe({
      userVisibleOnly: true,
      applicationServerKey: applicationServerKey
    }).then(async (subscription) => {
      const tokenResponse = await fetch("/push_subscriptions/csrf", { credentials: "same-origin", cache: "no-store" })
      if (!tokenResponse.ok || !tokenResponse.headers.get("content-type")?.includes("application/json")) return
      const { token } = await tokenResponse.json()
      const data = subscription.toJSON()
      await fetch("/push_subscriptions", {
        method: "POST", credentials: "same-origin",
        headers: { "Content-Type": "application/json", "X-CSRF-Token": token },
        body: JSON.stringify({ endpoint: subscription.endpoint, p256dh_key: data.keys.p256dh, auth_key: data.keys.auth })
      })
    }).catch(() => {})
  )
})

// Deep link to reading/target page when tapping notification
self.addEventListener("notificationclick", (event) => {
  event.notification.close()

  let target = new URL("/reading", self.location.origin)
  try {
    const proposed = new URL(event.notification.data?.path || "/reading", self.location.origin)
    if (proposed.origin === self.location.origin) target = proposed
  } catch (_) {}
  const targetPath = target.href

  event.waitUntil(
    self.clients.matchAll({ type: "window", includeUncontrolled: true }).then((clientList) => {
      // If a window is already open, focus it and navigate to target
      for (let i = 0; i < clientList.length; i++) {
        const client = clientList[i]
        const clientUrl = new URL(client.url)

        if (clientUrl.origin === self.location.origin && "focus" in client) {
          if (clientUrl.href !== targetPath && "navigate" in client) {
            return client.navigate(targetPath)
              .then((navigatedClient) => (navigatedClient || client).focus())
              .catch(() => client.focus())
          }
          return client.focus()
        }
      }

      // Otherwise open a new standalone window/tab
      if (self.clients.openWindow) {
        return self.clients.openWindow(targetPath)
      }
    })
  )
})
