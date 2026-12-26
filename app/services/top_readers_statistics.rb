# frozen_string_literal: true

class TopReadersStatistics
  def self.call(challenge:, date_range: nil, min_completion_percentage: 50)
    new(challenge, date_range, min_completion_percentage).call
  end

  def initialize(challenge, date_range = nil, min_completion_percentage = 50)
    @challenge = challenge
    @date_range = date_range
    @min_completion_percentage = min_completion_percentage
  end

  def call
    return [] unless @challenge

    current_date_in_tz = Time.current.in_time_zone(@challenge.timezone).to_date
    effective_end = [ @challenge.effective_stats_end_date, current_date_in_tz ].min
    return [] if effective_end < @challenge.effective_stats_start_date

    stats_range = @challenge.effective_stats_start_date..effective_end

    # Single query: get scheduled count (same for all users)
    scheduled_query = @challenge.readings.where(scheduled_date: stats_range)
    scheduled_query = scheduled_query.where(scheduled_date: @date_range) if @date_range
    scheduled_count = scheduled_query.count
    return [] if scheduled_count.zero?

    # Single query: get all reading IDs for the challenge up to today
    reading_ids = scheduled_query.pluck(:id)

    credits = ReadingCreditStatistics.new(@challenge, @challenge.user_challenge_enrollments.pluck(:user_id), @date_range).by_user_id
    qualifying_user_ids = credits.select { |_, row| row[:actual_completed].positive? && row[:completion_percentage] >= @min_completion_percentage }.keys
    return [] if qualifying_user_ids.empty?

    # Single query: most recent reading timestamp per user
    most_recent_readings = UserReading
      .where(reading_id: reading_ids, user_id: qualifying_user_ids)
      .group(:user_id)
      .maximum(:created_at)

    # Single query: load all qualifying users
    users = User.where(id: qualifying_user_ids).index_by(&:id)

    # Single query: group names map
    group_names_map = build_group_names_map(qualifying_user_ids)

    # Batch streaks for qualifying users
    streaks_map = StreakService.batch_current_streaks(qualifying_user_ids, @challenge)

    # Build results without any per-user queries
    qualifying_user_ids.filter_map do |user_id|
      user = users[user_id]
      next unless user

      credit = credits.fetch(user_id)
      raw_completed = credit[:actual_completed]
      completed = credit[:completed]
      completion_pct = credit[:completion_percentage]
      on_schedule_pct = credit[:on_schedule_percentage]

      {
        user: user,
        total_chapters_read: raw_completed,
        chapters_completed: completed,
        chapters_scheduled: scheduled_count,
        completion_percentage: completion_pct,
        on_schedule_percentage: on_schedule_pct,
        current_streak: streaks_map[user_id] || 0,
        avatar_url: nil,
        group_name: group_names_map[user_id],
        most_recent_reading_at: most_recent_readings[user_id]
      }
    end.sort_by { |d| [ -d[:completion_percentage], -d[:on_schedule_percentage], -(d[:most_recent_reading_at]&.to_i || 0) ] }
  end

  private

  def build_group_names_map(user_ids)
    return {} unless @challenge

    UserGroupEnrollment
      .joins(:group)
      .where(user_id: user_ids, groups: { challenge_id: @challenge.id })
      .select("user_group_enrollments.user_id", "groups.name as group_name")
      .each_with_object({}) do |enrollment, hash|
        hash[enrollment.user_id] ||= enrollment.group_name
      end
  end
end
