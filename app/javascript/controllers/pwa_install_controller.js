import { Controller } from "@hotwired/stimulus"

export default class extends Controller {
  static targets = [
    "installBanner",
    "iosModal",
    "firefoxModal",
    "androidModal",
    "standaloneNotificationCard",
    "installButton",
    "enableNotificationButton",
    "notificationSuccess"
  ]

  connect() {
    this.deferredPrompt = null

    this.handleBeforeInstallPrompt = (e) => {
      e.preventDefault()
      this.deferredPrompt = e
      this.evaluateDisplay()
    }

    this.handleAppInstalled = () => {
      this.deferredPrompt = null
      localStorage.setItem("pwa_install_dismissed", "true")
      localStorage.setItem("pwa_installed", "true")
      if (this.hasInstallBannerTarget) {
        this.installBannerTarget.classList.add("hidden")
      }
    }

    // Capture the beforeinstallprompt event (Android / Chromium)
    window.addEventListener("beforeinstallprompt", this.handleBeforeInstallPrompt)

    // Listen for app installed event
    window.addEventListener("appinstalled", this.handleAppInstalled)

    this.evaluateDisplay()
    this.syncExistingPushSubscription()
  }

  disconnect() {
    if (this.handleBeforeInstallPrompt) {
      window.removeEventListener("beforeinstallprompt", this.handleBeforeInstallPrompt)
    }
    if (this.handleAppInstalled) {
      window.removeEventListener("appinstalled", this.handleAppInstalled)
    }
  }

  // Reconcile the current browser subscription with the signed-in account on every connection.
  // Keeps laptop + phone subscriptions self-healing after key rotations or account switches.
  async syncExistingPushSubscription() {
    if (!("Notification" in window) || !("serviceWorker" in navigator) || !("PushManager" in window)) return
    if (Notification.permission !== "granted") return

    try {
      const registration = await navigator.serviceWorker.getRegistration("/")
      if (!registration) return

      const subscription = await registration.pushManager.getSubscription()
      if (!subscription) return

      const json = subscription.toJSON ? subscription.toJSON() : {}
      const p256dh = json.keys?.p256dh || this.arrayBufferToBase64(subscription.getKey("p256dh"))
      const auth = json.keys?.auth || this.arrayBufferToBase64(subscription.getKey("auth"))
      const endpoint = subscription.endpoint || json.endpoint
      if (!endpoint || !p256dh || !auth) return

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

      if (response.ok) {
        // Ownership is reconciled on every authenticated page connection.
      }
    } catch (e) {
      console.warn("Background push subscription sync skipped:", e)
    }
  }

  evaluateDisplay() {
    const isStandalone = this.checkIsStandalone()
    const isFirefoxMobile = this.checkIsFirefoxMobile()
    const isMobile = this.checkIsMobile()
    const isDismissed = localStorage.getItem("pwa_install_dismissed") === "true" || localStorage.getItem("pwa_installed") === "true"

    if (isStandalone) {
      // In standalone mode, hide install banner
      if (this.hasInstallBannerTarget) {
        this.installBannerTarget.classList.add("hidden")
      }

      // Check if standalone notification prompt should show (only once, if not dismissed)
      this.checkStandaloneNotificationStatus()
    } else if (isFirefoxMobile) {
      // Firefox Mobile supports Web Push directly in-browser without requiring standalone mode.
      // Prioritize showing the notification onboarding card if permission is still "default"
      // and not yet dismissed; otherwise show the install banner if not dismissed.
      const isNotificationDismissed = localStorage.getItem("pwa_standalone_notification_dismissed") === "true"
      if ("Notification" in window && Notification.permission === "default" && !isNotificationDismissed) {
        if (this.hasInstallBannerTarget) {
          this.installBannerTarget.classList.add("hidden")
        }
        this.checkStandaloneNotificationStatus()
      } else if (!isDismissed && this.hasInstallBannerTarget) {
        this.installBannerTarget.classList.remove("hidden")
      }
    } else if (isMobile && !isDismissed) {
      // Show install banner only if never dismissed/installed
      if (this.hasInstallBannerTarget) {
        this.installBannerTarget.classList.remove("hidden")
      }
    } else {
      if (this.hasInstallBannerTarget) {
        this.installBannerTarget.classList.add("hidden")
      }
    }
  }

  checkIsStandalone() {
    return (
      window.matchMedia("(display-mode: standalone)").matches ||
      window.navigator.standalone === true ||
      document.referrer.includes("android-app://")
    )
  }

  checkIsIOS() {
    return (
      (/iPad|iPhone|iPod/.test(navigator.userAgent) ||
        (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1)) &&
      !window.MSStream
    )
  }

  checkIsFirefoxMobile() {
    return /Android.*Firefox|Firefox.*Android|FxiOS/i.test(navigator.userAgent) && !this.checkIsIOS()
  }

  checkIsMobile() {
    return this.checkIsIOS() || this.checkIsFirefoxMobile() || /Android|webOS|BlackBerry|IEMobile|Opera Mini/i.test(navigator.userAgent)
  }

  dismissInstall() {
    localStorage.setItem("pwa_install_dismissed", "true")
    if (this.hasInstallBannerTarget) {
      this.installBannerTarget.classList.add("hidden")
    }
  }

  promptInstall() {
    // Hide and permanently dismiss banner so it never reappears in browser
    this.dismissInstall()

    if (this.deferredPrompt) {
      // Android native prompt
      this.deferredPrompt.prompt()
      this.deferredPrompt.userChoice.then((choiceResult) => {
        if (choiceResult.outcome === "accepted") {
          localStorage.setItem("pwa_installed", "true")
        }
        this.deferredPrompt = null
      })
    } else if (this.checkIsFirefoxMobile()) {
      this.showFirefoxModal()
    } else if (this.checkIsIOS()) {
      this.showIosModal()
    } else {
      this.showAndroidModal()
    }
  }

  showIosModal() {
    this.dismissInstall()
    if (this.hasIosModalTarget) {
      this.iosModalTarget.showModal()
    }
  }

  closeIosModal() {
    this.dismissInstall()
    if (this.hasIosModalTarget) {
      this.iosModalTarget.close()
    }
  }

  showFirefoxModal() {
    this.dismissInstall()
    if (this.hasFirefoxModalTarget) {
      this.firefoxModalTarget.showModal()
    }
  }

  closeFirefoxModal() {
    this.dismissInstall()
    if (this.hasFirefoxModalTarget) {
      this.firefoxModalTarget.close()
    }
  }

  showAndroidModal() {
    this.dismissInstall()
    if (this.hasAndroidModalTarget) {
      this.androidModalTarget.showModal()
    }
  }

  closeAndroidModal() {
    this.dismissInstall()
    if (this.hasAndroidModalTarget) {
      this.androidModalTarget.close()
    }
  }

  dismissStandaloneNotification() {
    localStorage.setItem("pwa_standalone_notification_dismissed", "true")
    if (this.hasStandaloneNotificationCardTarget) {
      this.standaloneNotificationCardTarget.classList.add("hidden")
    }
  }

  async checkStandaloneNotificationStatus() {
    if (!("Notification" in window) || !("serviceWorker" in navigator) || !("PushManager" in window)) {
      return
    }

    const isNotificationDismissed = localStorage.getItem("pwa_standalone_notification_dismissed") === "true"

    // Only show if user has never dismissed it AND permission is still default
    if (!isNotificationDismissed && Notification.permission === "default") {
      if (this.hasStandaloneNotificationCardTarget) {
        this.standaloneNotificationCardTarget.classList.remove("hidden")
      }
    } else {
      if (this.hasStandaloneNotificationCardTarget) {
        this.standaloneNotificationCardTarget.classList.add("hidden")
      }
    }
  }

  async getServiceWorkerRegistration() {
    let registration = await navigator.serviceWorker.getRegistration("/")
    if (!registration) {
      registration = await navigator.serviceWorker.register("/service-worker", { scope: "/" })
    }
    return await navigator.serviceWorker.ready
  }

  async enablePushNotifications() {
    if (!("Notification" in window) || !("serviceWorker" in navigator) || !("PushManager" in window)) {
      alert("Push notifications are not supported on this browser.")
      return
    }

    if (this.hasEnableNotificationButtonTarget) {
      this.enableNotificationButtonTarget.disabled = true
    }

    try {
      const permission = await Notification.requestPermission()
      if (permission !== "granted") {
        localStorage.setItem("pwa_standalone_notification_dismissed", "true")
        if (this.hasStandaloneNotificationCardTarget) {
          this.standaloneNotificationCardTarget.classList.add("hidden")
        }
        return
      }

      const registration = await this.getServiceWorkerRegistration()
      const vapidMeta = document.querySelector('meta[name="vapid-public-key"]')
      const vapidPublicKey = vapidMeta ? vapidMeta.content : ""

      if (!vapidPublicKey) {
        console.warn("VAPID public key not found")
        return
      }

      const applicationServerKey = this.urlBase64ToUint8Array(vapidPublicKey)
      let subscription
      try {
        subscription = await registration.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: applicationServerKey
        })
      } catch (subErr) {
        // Firefox Mobile may throw InvalidStateError if an older subscription exists with a different key
        const existing = await registration.pushManager.getSubscription()
        if (existing) {
          await existing.unsubscribe()
        }
        subscription = await registration.pushManager.subscribe({
          userVisibleOnly: true,
          applicationServerKey: applicationServerKey
        })
      }

      const json = subscription.toJSON ? subscription.toJSON() : {}
      const p256dh = json.keys?.p256dh || this.arrayBufferToBase64(subscription.getKey("p256dh"))
      const auth = json.keys?.auth || this.arrayBufferToBase64(subscription.getKey("auth"))
      const csrfMeta = document.querySelector('meta[name="csrf-token"]')
      const csrfToken = csrfMeta ? csrfMeta.content : ""

      const response = await fetch("/push_subscriptions", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": csrfToken
        },
        body: JSON.stringify({
          endpoint: subscription.endpoint || json.endpoint,
          p256dh_key: p256dh,
          auth_key: auth
        })
      })

      if (response.ok) {
        localStorage.setItem("pwa_standalone_notification_dismissed", "true")
        // Ownership is reconciled on every authenticated page connection.

        if (this.hasFirefoxModalTarget && this.firefoxModalTarget.open) {
          this.firefoxModalTarget.close()
        }
        if (this.hasAndroidModalTarget && this.androidModalTarget.open) {
          this.androidModalTarget.close()
        }
        if (this.hasEnableNotificationButtonTarget) {
          this.enableNotificationButtonTarget.classList.add("hidden")
        }
        if (this.hasNotificationSuccessTarget) {
          this.notificationSuccessTarget.classList.remove("hidden")
        }

        setTimeout(() => {
          if (this.hasStandaloneNotificationCardTarget) {
            this.standaloneNotificationCardTarget.classList.add("hidden")
          }
        }, 2500)
      } else {
        throw new Error("Could not save notification settings. Please try again from Account settings.")
      }
    } catch (error) {
      console.error("Error enabling push notifications:", error)
      if (this.hasEnableNotificationButtonTarget) {
        this.enableNotificationButtonTarget.disabled = false
        this.enableNotificationButtonTarget.textContent = "Retry Enable Notifications"
      }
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
