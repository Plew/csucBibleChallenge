# Form object for a single administrator announcement; deliveries live in the durable outbox.
class ChallengeNotification
  include ActiveModel::Model

  attr_accessor :title, :body, :submission_token
  validates :title, presence: true, length: { maximum: 100 }
  validates :body, presence: true, length: { maximum: 500 }

  def self.subscriptions(challenge)
    PushSubscription.where(user_id: challenge.users.where(group_reminder_push: true).select(:id))
  end

  def queue!(challenge:, sender:, submission_id:)
    count = 0
    NotificationDelivery.transaction do
      self.class.subscriptions(challenge).includes(:user).find_each do |subscription|
        NotificationDelivery.reserve(user: subscription.user, challenge: challenge, kind: "announcement",
          key: "#{sender.id}/#{submission_id}", channel: "push", push_subscription: subscription,
          payload: { title: title, body: body,
            path: Rails.application.routes.url_helpers.reading_path(challenge_id: challenge.id),
            tag: "announcement-#{challenge.id}-#{submission_id}" }, expires_at: 24.hours.from_now)
        count += 1
      end
    end
    # Keep message text and device endpoints out of logs.
    Rails.logger.info("challenge_announcement challenge_id=#{challenge.id} sender_id=#{sender.id} submission_id=#{submission_id} devices=#{count}")
    count
  end
end
