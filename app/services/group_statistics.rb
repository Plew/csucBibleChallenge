# frozen_string_literal: true

class GroupStatistics
  attr_reader :group, :date_range

  def initialize(group, date_range = nil)
    @group = group
    @date_range = date_range
  end

  def group_size
    group.users.count
  end

  def last_membership_change_date
    group.user_group_enrollments.maximum(:updated_at)&.to_date
  end

  # For a given date, percentage of group members who completed the reading
  def check_in_percentage(date)
    check_in_percentages(date..date).fetch(date, 0)
  end

  def check_in_percentages(dates)
    scheduled = group.challenge.readings.where(scheduled_date: dates).group(:scheduled_date).count
    user_ids = group.users.pluck(:id)
    return {} if scheduled.empty? || user_ids.empty?

    counts = UserReading.joins(:reading).where(user_id: user_ids,
      readings: { challenge_id: group.challenge_id, scheduled_date: dates })
      .group(:user_id, "readings.scheduled_date").count
    completed_by_date = Hash.new(0)
    counts.each do |(_user_id, date), count|
      date = date.to_date
      completed_by_date[date] += 1 if count == scheduled.fetch(date)
    end
    scheduled.keys.index_with { |date| (100.0 * completed_by_date[date] / user_ids.size).floor }
  end

  # Longest streak where every member completed the reading
  def longest_group_streak
    challenge = group.challenge
    group_user_ids = group.users.pluck(:id)
    dates_query = challenge.readings
    dates_query = dates_query.where("scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
    dates_query = dates_query.where("scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
    dates = dates_query.order(:scheduled_date).pluck(:scheduled_date).uniq
    max_streak = 0
    current_streak = 0
    dates.each do |date|
      reading = challenge.readings.find_by(scheduled_date: date)
      next unless reading
      completed_count = UserReading.where(user_id: group_user_ids, reading_id: reading.id).count
      if completed_count == group_user_ids.size && group_user_ids.size > 0
        current_streak += 1
        max_streak = [ max_streak, current_streak ].max
      else
        current_streak = 0
      end
    end
    max_streak
  end

  def total_chapters_read
    group_user_ids = group.users.pluck(:id)
    query = UserReading.joins(:reading).where(user_id: group_user_ids, readings: { challenge_id: group.challenge_id })
    query = query.where("readings.scheduled_date >= ?", group.challenge.stats_start_date) if group.challenge.stats_start_date.present?
    query = query.where("readings.scheduled_date <= ?", group.challenge.stats_end_date) if group.challenge.stats_end_date.present?
    query.count
  end

  def completion_percentage
    rows = credits.values
    return 0 if rows.empty?
    total = rows.sum { |row| row[:scheduled] }
    total.zero? ? 0 : (100.0 * rows.sum { |row| row[:completed] } / total).floor
  end

  def on_schedule_percentage
    rows = credits.values
    rows.empty? ? 0 : rows.sum { |row| row[:on_schedule_percentage] } / rows.size
  end

  private

  def credits
    @credits ||= ReadingCreditStatistics.new(group.challenge, group.users.pluck(:id), date_range).by_user_id
  end
end
