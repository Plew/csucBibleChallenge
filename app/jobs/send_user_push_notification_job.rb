# frozen_string_literal: true

class SendUserPushNotificationJob < ApplicationJob
  queue_as :default

  def perform(user_id, title:, body:, path: "/reading", tag: nil, challenge_id: nil, expires_at: nil)
    user = User.find_by(id: user_id)
    return unless user

    NotificationDelivery.push(user: user, challenge: Challenge.find_by(id: challenge_id), kind: "freeze", key: tag || job_id,
      expires_at: expires_at || 1.hour.from_now, title: title, body: body, path: path, tag: tag)
  end
end
