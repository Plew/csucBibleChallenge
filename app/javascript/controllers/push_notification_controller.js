import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "toggle",
    "testButton",
    "statusMessage",
    "iosNotice",
    "deviceCount"
  ]

  async connect() {
    const isIOS = this.checkIsIOS()
    const isStandalone = window.matchMedia("(display-mode: standalone)").matches || window.navigator.standalone === true

    if (isIOS && !isStandalone) {
      if (this.hasIosNoticeTarget) this.iosNoticeTarget.classList.remove("hidden")
      if (this.hasToggleTarget) this.toggleTarget.disabled = true
      return
    }

    if (!("serviceWorker" in navigator) || !("PushManager" in window)) {
      if (this.hasStatusMessageTarget) {
        this.statusMessageTarget.textContent = "Push notifications are not supported on this browser."
      }
      if (this.hasToggleTarget) this.toggleTarget.disabled = true
      return
    }

    try {
      const registration = await this.getServiceWorkerRegistration()
      const subscription = await registration.pushManager.getSubscription()

      if (subscription && Notification.permission === "granted") {
        if (this.hasToggleTarget) this.toggleTarget.checked = true
        // Silently verify/sync this device's subscription with Rails (heals expired/rotated endpoints or account switches)
        await this.syncSubscriptionToServer(subscription)
      } else if (this.hasToggleTarget) {
        this.toggleTarget.checked = false
      }
    } catch (e) {
      console.warn("Push subscription check error:", e)
    }
  }

  checkIsIOS() {
    return (
      (/iPad|iPhone|iPod/.test(navigator.userAgent) ||
        (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1)) &&
      !window.MSStream
    )
  }

  async getServiceWorkerRegistration() {
    let registration = await navigator.serviceWorker.getRegistration("/")
    if (!registration) {
      registration = await navigator.serviceWorker.register("/service-worker", { scope: "/" })
    }
    return await navigator.serviceWorker.ready
  }

  async toggle() {
    if (this.hasToggleTarget) this.toggleTarget.disabled = true
    try {
      if (this.toggleTarget.checked) {
        await this.subscribe()
      } else {
        await this.unsubscribe()
      }
    } finally {
      if (this.hasToggleTarget) this.toggleTarget.disabled = false
    }
  }

  async subscribe() {
    try {
      const permission = await Notification.requestPermission()
      if (permission !== "granted") {
        if (this.hasToggleTarget) this.toggleTarget.checked = false
        if (this.hasStatusMessageTarget) {
          this.statusMessageTarget.textContent = "Notification permission was denied in browser settings."
        }
        return null
      }

      const registration = await this.getServiceWorkerRegistration()
      const vapidPublicKey = document.querySelector('meta[name="vapid-public-key"]')?.content

      if (!vapidPublicKey) {
        throw new Error("VAPID public key not found on page.")
      }

      const applicationServerKey = this.urlBase64ToUint8Array(vapidPublicKey)
      let subscription
      try {
        subscription = await registration.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: applicationServerKey
        })
      } catch (subErr) {
        // Firefox Mobile / browsers with rotated keys may throw InvalidStateError if an older subscription exists
        const existing = await registration.pushManager.getSubscription()
        if (existing) {
          await existing.unsubscribe()
        }
        subscription = await registration.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: applicationServerKey
        })
      }

      const data = await this.syncSubscriptionToServer(subscription)
      if (!data) {
        throw new Error("Failed to save push subscription on server.")
      }

      if (this.hasToggleTarget) this.toggleTarget.checked = true
      if (this.hasStatusMessageTarget) {
        const count = data.subscriptions_count
        const suffix = count > 1 ? ` (${count} devices active on your account)` : ""
        this.statusMessageTarget.textContent = `Notifications enabled on this device!${suffix}`
        setTimeout(() => { if (this.hasStatusMessageTarget) this.statusMessageTarget.textContent = "" }, 4000)
      }

      return subscription
    } catch (error) {
      console.error("Subscribe error:", error)
      if (this.hasToggleTarget) this.toggleTarget.checked = false
      if (this.hasStatusMessageTarget) {
        this.statusMessageTarget.textContent = error.message
      }
      return null
    }
  }

  async syncSubscriptionToServer(subscription) {
    const json = subscription.toJSON ? subscription.toJSON() : {}
    const p256dh = json.keys?.p256dh || this.arrayBufferToBase64(subscription.getKey("p256dh"))
    const auth = json.keys?.auth || this.arrayBufferToBase64(subscription.getKey("auth"))
    const endpoint = subscription.endpoint || json.endpoint
    if (!endpoint || !p256dh || !auth) return null

    const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content
    const response = await fetch("/push_subscriptions", {
      method: "POST",
      headers: {
        "Content-Type": "application/json",
        "X-CSRF-Token": csrfToken || ""
      },
      body: JSON.stringify({
        endpoint: endpoint,
        p256dh_key: p256dh,
        auth_key: auth
      })
    })

    if (!response.ok) return null

    const data = await response.json().catch(() => ({ success: true }))
    this.updateDeviceCount(data.subscriptions_count)
    return data
  }

  async unsubscribe() {
    try {
      const registration = await this.getServiceWorkerRegistration()
      const subscription = await registration.pushManager.getSubscription()

      if (subscription) {
        const endpoint = subscription.endpoint
        await subscription.unsubscribe()

        const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content

        const response = await fetch("/push_subscriptions", {
          method: "DELETE",
          headers: {
            "Content-Type": "application/json",
            "X-CSRF-Token": csrfToken || ""
          },
          body: JSON.stringify({ endpoint: endpoint })
        })

        if (response.ok) {
          const data = await response.json().catch(() => ({}))
          this.updateDeviceCount(data.subscriptions_count)
        }
      }

      if (this.hasToggleTarget) this.toggleTarget.checked = false
      if (this.hasStatusMessageTarget) {
        this.statusMessageTarget.textContent = "Notifications disabled on this device."
        setTimeout(() => { if (this.hasStatusMessageTarget) this.statusMessageTarget.textContent = "" }, 3000)
      }
    } catch (error) {
      console.error("Unsubscribe error:", error)
    }
  }

  async sendTestPush() {
    if (this.hasTestButtonTarget) {
      this.testButtonTarget.disabled = true
      this.testButtonTarget.textContent = "Sending..."
    }

    try {
      // If toggle is ON, make sure this browser's subscription is synced before testing
      if (this.hasToggleTarget && this.toggleTarget.checked && "serviceWorker" in navigator) {
        const registration = await this.getServiceWorkerRegistration()
        const existing = await registration.pushManager.getSubscription()
        if (existing) {
          await this.syncSubscriptionToServer(existing)
        }
      }

      const csrfToken = document.querySelector('meta[name="csrf-token"]')?.content

      const response = await fetch("/push_subscriptions/test", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": csrfToken || ""
        }
      })

      const data = await response.json()
      if (typeof data.subscriptions_count === "number") {
        this.updateDeviceCount(data.subscriptions_count)
      }

      if (response.ok && data.success) {
        if (this.hasStatusMessageTarget) {
          const sentLabel = data.sent_count > 1 ? ` to ${data.sent_count} devices` : ""
          this.statusMessageTarget.textContent = `🔔 Test push notification sent${sentLabel}!`
        }
      } else {
        if (this.hasStatusMessageTarget) {
          this.statusMessageTarget.textContent = data.error || "Failed to send test push."
        }
      }
    } catch (error) {
      if (this.hasStatusMessageTarget) {
        this.statusMessageTarget.textContent = error.message
      }
    } finally {
      if (this.hasTestButtonTarget) {
        this.testButtonTarget.disabled = false
        this.testButtonTarget.textContent = "Send Test Notification"
      }
    }
  }

  updateDeviceCount(count) {
    if (!this.hasDeviceCountTarget || typeof count !== "number") return

    if (count === 0) {
      this.deviceCountTarget.textContent = "No devices connected"
    } else if (count === 1) {
      this.deviceCountTarget.textContent = "1 device connected"
    } else {
      this.deviceCountTarget.textContent = `${count} devices connected`
    }
  }

  arrayBufferToBase64(buffer) {
    if (!buffer) return ""
    const bytes = new Uint8Array(buffer)
    let binary = ""
    for (let i = 0; i < bytes.byteLength; i++) {
      binary += String.fromCharCode(bytes[i])
    }
    return window.btoa(binary)
  }

  urlBase64ToUint8Array(base64String) {
    const padding = "=".repeat((4 - (base64String.length % 4)) % 4)
    const base64 = (base64String + padding).replace(/-/g, "+").replace(/_/g, "/")
    const rawData = window.atob(base64)
    const outputArray = new Uint8Array(rawData.length)
    for (let i = 0; i < rawData.length; ++i) {
      outputArray[i] = rawData.charCodeAt(i)
    }
    return outputArray
  }
}
