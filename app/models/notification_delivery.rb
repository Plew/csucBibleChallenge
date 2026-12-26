# Durable outbox. Queue jobs are wake-ups; this row is the delivery's source of truth.
class NotificationDelivery < ApplicationRecord
  belongs_to :user
  belongs_to :challenge, optional: true
  belongs_to :push_subscription, optional: true
  validates :deduplication_key, presence: true
  validates :channel, inclusion: { in: %w[push email] }
  after_create_commit :enqueue

  def self.reserve(user:, challenge: nil, kind:, key:, channel:, payload:, expires_at:, push_subscription: nil)
    create_or_find_by!(deduplication_key: "#{channel}/#{user.id}/#{challenge&.id}/#{kind}/#{key}/#{push_subscription&.id}") do |delivery|
      delivery.assign_attributes(user: user, challenge: challenge, kind: kind, channel: channel,
        payload: payload, expires_at: expires_at, available_at: Time.current, push_subscription: push_subscription)
    end
  end

  def self.push(user:, challenge: nil, kind:, key:, expires_at: 1.hour.from_now, **payload)
    user.push_subscriptions.find_each do |subscription|
      reserve(user: user, challenge: challenge, kind: kind, key: key, channel: "push",
        payload: payload, expires_at: expires_at, push_subscription: subscription)
    end
  end

  def self.daily_reading(user, challenge, readings)
    return if readings.empty? || !user.daily_email?
    date = readings.first.scheduled_date
    reserve(user: user, challenge: challenge, kind: "daily", key: date, channel: "email",
      payload: { reading_ids: readings.map(&:id) }, expires_at: date.in_time_zone(challenge.timezone).end_of_day)
  end

  def enqueue
    DeliverNotificationJob.perform_later(id)
  rescue StandardError => e
    # A recurring dispatcher will pick up the committed pending record.
    Rails.logger.error("notification_enqueue_failed delivery_id=#{id} error=#{e.class}")
  end

  def permitted?
    return false if challenge && !user.user_challenge_enrollments.exists?(challenge_id: challenge_id)
    return false if channel == "push" && (!push_subscription || push_subscription.user_id != user_id)
    case kind
    when "daily" then user.daily_email?
    when "smart" then user.smart_reminder_enabled?
    when "streak", "comeback", "freeze" then channel == "push" ? user.streak_reminder_push? : user.streak_reminder_email?
    when "group", "announcement", "activity" then channel == "push" ? user.group_reminder_push? : user.group_reminder_email?
    else true
    end
  end
end
