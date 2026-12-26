# frozen_string_literal: true

class ProcessStreakFreezesJob < ApplicationJob
  queue_as :default

  def perform
    Challenge.where(streak_freezes_enabled: true).where("end_date >= ? AND start_date <= ?", Date.current - 1, Date.current + 1).find_each do |challenge|
      today = Time.current.in_time_zone(challenge.timezone).to_date
      yesterday = today - 1.day
      next if yesterday < challenge.start_date

      yesterday_reading_ids = challenge.readings.where(scheduled_date: yesterday).pluck(:id)
      next if yesterday_reading_ids.empty?

      # Pre-filter to enrollments that actually have freezes available
      enrollments = challenge.user_challenge_enrollments
                             .where("streak_freezes_count > 0")
                             .includes(:user)

      # Skip users who already completed yesterday's reading or already have a freeze for yesterday
      completed_yesterday_ids = UserReading.where(reading_id: yesterday_reading_ids, completed_on: yesterday)
                                           .group(:user_id).having("COUNT(*) = ?", yesterday_reading_ids.size).pluck(:user_id).to_set
      already_frozen_ids = StreakFreeze.where(challenge_id: challenge.id, used_on_date: yesterday)
                                       .pluck(:user_id).to_set

      enrollments.find_each do |enrollment|
        user = enrollment.user
        next unless user
        next if completed_yesterday_ids.include?(user.id) || already_frozen_ids.include?(user.id)

        service = StreakService.new(user, challenge)
        applied = service.apply_needed_freezes!(up_to_date: yesterday)
        next if applied.empty?
        next unless user.streak_reminder_push?

        streak = service.current_streak(as_of: today)
        remaining = service.freezes_available
        SendUserPushNotificationJob.perform_later(
          user.id,
          title: "❄️ Streak Freeze Used!",
          body: "Your #{streak}-day reading streak was protected! (#{remaining} freeze#{'s' unless remaining == 1} remaining — read today to keep it going!)",
          path: Rails.application.routes.url_helpers.reading_path(challenge_id: challenge.id, date: today),
          challenge_id: challenge.id,
          expires_at: today.in_time_zone(challenge.timezone).end_of_day,
          tag: "streak-freeze-#{challenge.id}-#{yesterday}"
        )
      end
    end
  end
end
