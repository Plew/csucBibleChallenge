# frozen_string_literal: true

class TopGroupsStatistics
  def self.call(challenge: nil, date_range: nil)
    new(challenge, date_range).call
  end

  def initialize(challenge = nil, date_range = nil)
    @challenge = challenge
    @date_range = date_range
  end

  def call
    return [] unless @challenge

    today = Time.current.in_time_zone(@challenge.timezone).to_date

    # Single query: all readings scheduled for today (supports multi-chapter days)
    todays_reading_ids = @challenge.readings.where(scheduled_date: today).pluck(:id)

    # Single query: load all groups with user counts
    groups = @challenge.groups.includes(users: { avatar_attachment: :blob })
    return [] if groups.empty?

    completed_user_ids = if todays_reading_ids.any?
      # Single query: users who completed ALL chapters scheduled for today
      UserReading
        .where(reading_id: todays_reading_ids)
        .group(:user_id)
        .count
        .select { |_uid, count| count == todays_reading_ids.size }
        .keys
        .to_set
    else
      Set.new
    end

    groups.map do |group|
      group_user_ids = group.users.map(&:id)
      group_size = group_user_ids.length
      next if group_size.zero?

      today_completed = group_user_ids.count { |uid| completed_user_ids.include?(uid) }
      today_pct = (today_completed.to_f / group_size * 100)

      {
        group: group,
        completion_percentage: 0,
        on_schedule_percentage: 0,
        group_size: group_size,
        total_chapters_read: 0,
        today_check_in_percentage: today_pct,
        today_members_completed: today_completed,
        today_total_members: group_size
      }
    end.compact
       .sort_by { |d| -d[:today_check_in_percentage] }
       .first(20)
  end
end
