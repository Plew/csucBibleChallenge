# frozen_string_literal: true

class UserStatistics
  attr_reader :user, :challenge

  def initialize(user, challenge)
    @user = user
    @challenge = challenge
  end

  # Percentage of readings completed by the user up to the current date (within stats date range)
  def completion_rate
    ReadingCreditStatistics.new(challenge, [ user.id ]).by_user_id.fetch(user.id)[:completion_percentage]
  end

  def current_streak
    streak_service.current_streak
  end

  def streak_freezes_count
    streak_service.freezes_available
  end

  # Longest streak of consecutive days with completed readings
  def longest_streak
    streak_service.longest_streak
  end

  def join_date
    user.user_challenge_enrollments.find_by(challenge: challenge)&.created_at&.to_date
  end

  def days_since_last_activity
    last = last_activity_date
    last ? (Date.current - last).to_i : nil
  end

  def last_check_in_date
    user.user_readings.joins(:reading)
        .where(readings: { challenge_id: challenge.id, scheduled_date: challenge.stats_date_range })
        .maximum(:completed_on)
  end

  def last_login_date
    user.last_login_at&.to_date if user.respond_to?(:last_login_at)
  end

  # Percentage of completed readings that were completed on their scheduled date
  def on_schedule_percentage
    on_schedule_stats.percentage
  end

  private

  def on_schedule_stats
    @on_schedule_stats ||= OnScheduleStatistic.new(user, challenge)
  end

  def streak_service
    @streak_service ||= StreakService.new(user, challenge)
  end

  def last_activity_date
    [ last_check_in_date, last_login_date ].compact.max
  end
end
