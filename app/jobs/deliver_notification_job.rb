class DeliverNotificationJob < ApplicationJob
  queue_as :notifications
  MAX_ATTEMPTS = 8

  def perform(id)
    # A conditional update prevents duplicate queue entries from sending concurrently.
    claimed = NotificationDelivery.where(id: id, status: "pending").where("available_at <= ?", Time.current)
      .update_all([ "status = ?, locked_at = ?, attempts = attempts + 1", "processing", Time.current ])
    return if claimed.zero?
    delivery = NotificationDelivery.find(id)
    if delivery.expires_at <= Time.current || !delivery.permitted?
      delivery.update!(status: "cancelled", locked_at: nil)
      return
    end
    outcome = delivery.channel == "push" ? deliver_push(delivery) : deliver_email(delivery)
    if outcome == :sent
      delivery.update!(status: "delivered", delivered_at: Time.current, locked_at: nil, last_error: nil)
    elsif [ :expired, :invalid ].include?(outcome)
      delivery.update!(status: "failed", locked_at: nil, last_error: outcome)
    else
      retry_delivery(delivery, outcome.to_s)
    end
    Rails.logger.info("notification_delivery id=#{delivery.id} channel=#{delivery.channel} outcome=#{outcome} attempts=#{delivery.attempts}")
  rescue FallbackDeliveryMethod::RateLimited => e
    retry_delivery(delivery, "email_rate_limited", minimum_delay: e.retry_after) if delivery&.persisted?
    Rails.logger.warn("notification_delivery id=#{id} outcome=email_rate_limited")
  rescue StandardError => e
    retry_delivery(delivery, e.class.name) if delivery&.persisted?
    Rails.logger.error("notification_delivery id=#{id} error=#{e.class}")
  end

  private

  def retry_delivery(delivery, error, minimum_delay: 0)
    delay = [ 30 * (2 ** [ delivery.attempts, MAX_ATTEMPTS ].min), 3600 ].min
    delay = [ [ delay, minimum_delay ].max, [ delivery.expires_at - Time.current, 0 ].max ].min
    next_at = Time.current + delay.seconds + rand(0..15).seconds
    status = delivery.attempts >= MAX_ATTEMPTS || next_at >= delivery.expires_at ? "failed" : "pending"
    delivery.update!(status: status, available_at: next_at, locked_at: nil, last_error: error)
  end

  def deliver_push(delivery)
    WebPushService.deliver_one(delivery.push_subscription,
      payload: WebPushService.build_payload(**delivery.payload.symbolize_keys),
      ttl: [ (delivery.expires_at - Time.current).to_i, 3600 ].min)
  end

  def deliver_email(delivery)
    data = delivery.payload
    user = delivery.user
    challenge = delivery.challenge
    reading = challenge.readings.find_by(id: data["reading_id"])
    mail = case delivery.kind
    when "daily"
      readings = challenge.readings.where(id: data["reading_ids"]).order(:book_number, :chapter_number).to_a
      return :invalid if readings.empty?
      token = EmailLoginToken.find_by(id: data["login_token_id"])
      unless token
        token = EmailLoginToken.create!(user: user, challenge: challenge, reading: readings.first, sent_at: Time.current)
        delivery.update!(payload: data.merge("login_token_id" => token.id))
      end
      UserMailer.daily_reading(user, readings, token)
    when "streak"
      UserMailer.streak_reminder(user, challenge, data["streak"], data["reading_title"], reading)
    when "comeback"
      UserMailer.comeback_reminder(user, challenge, data["reading_title"], reading)
    when "group"
      group = challenge.groups.find_by(id: data["group_id"])
      return :invalid unless group && group.users.exists?(id: user.id)
      UserMailer.group_reminder(user, group, data["checked_in_count"], data["total_members"], data["reading_title"], reading)
    else
      return :invalid
    end
    mail.deliver_now
    :sent
  end
end
