# frozen_string_literal: true

class PushSubscriptionsController < ApplicationController
  before_action :require_login
  rate_limit to: 30, within: 1.minute, only: :create
  rate_limit to: 3, within: 1.minute, only: :test

  def csrf
    response.headers["Cache-Control"] = "no-store"
    render json: { token: form_authenticity_token }
  end

  def create
    endpoint = params[:endpoint] || params.dig(:push_subscription, :endpoint)
    p256dh_key = params[:p256dh_key] || params.dig(:push_subscription, :p256dh_key)
    auth_key = params[:auth_key] || params.dig(:push_subscription, :auth_key)

    token = cookies.encrypted[:push_device_token].presence || SecureRandom.urlsafe_base64(32)
    current_user.with_lock do
      subscription = PushSubscription.find_or_initialize_by(endpoint: endpoint)
      if subscription.persisted? && subscription.user_id != current_user.id && subscription.device_token != token
        render json: { success: false, error: "Please reset notifications on this device." }, status: :conflict
        return
      end
      previous = PushSubscription.where(device_token: token).where.not(id: subscription.id)
      replacing_own_device = previous.where(user_id: current_user.id).exists?
      if subscription.new_record? && !replacing_own_device && current_user.push_subscriptions.count >= PushSubscription::MAX_DEVICES
        render json: { success: false, error: "Device limit reached." }, status: :unprocessable_content
        return
      end
      subscription.assign_attributes(user: current_user, p256dh_key: p256dh_key, auth_key: auth_key, device_token: token)
      unless subscription.valid?
        render json: { success: false, errors: subscription.errors.full_messages }, status: :unprocessable_content
        return
      end
      # Validate first; the transaction restores the old endpoint if saving the replacement fails.
      previous.destroy_all
      if subscription.save!
        cookies.encrypted[:push_device_token] = { value: token, httponly: true, secure: request.ssl?, same_site: :lax, expires: 1.year.from_now }
        render json: { success: true, subscriptions_count: current_user.push_subscriptions.count }
      else
        render json: { success: false, errors: subscription.errors.full_messages }, status: :unprocessable_content
      end
    end
  rescue ActiveRecord::RecordNotUnique
    render json: { success: false, error: "Subscription changed; please retry." }, status: :conflict
  end

  def destroy
    endpoint = params[:endpoint] || params.dig(:push_subscription, :endpoint)
    subscription = current_user.push_subscriptions.find_by(endpoint: endpoint)
    subscription&.destroy
    render json: { success: true, subscriptions_count: current_user.push_subscriptions.count }, status: :ok
  end

  def test
    device_token = cookies.encrypted[:push_device_token].presence
    subscription = if device_token
      current_user.push_subscriptions.find_by(device_token: device_token)
    end

    if subscription.nil?
      render json: { success: false, error: "No active push subscriptions found on this account." }, status: :unprocessable_entity
      return
    end

    result = WebPushService.send_to_subscriptions(
      current_user.push_subscriptions.where(id: subscription.id),
      title: "And God Said — Notifications Active! 🔔",
      body: "Push notifications are working on your device. You'll receive daily reading reminders and group alerts!",
      path: "/reading",
      tag: "test-notification"
    )

    if result.any_sent?
      render json: {
        success: true,
        sent_count: result.sent,
        expired_count: result.expired,
        subscriptions_count: current_user.push_subscriptions.count
      }
    else
      render json: {
        success: false,
        error: "Failed to deliver push notification. Please toggle notifications off and back on."
      }, status: :unprocessable_entity
    end
  end
end
