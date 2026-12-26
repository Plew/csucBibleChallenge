# Calendar-day graph data: a multi-chapter day is complete only when every chapter is read.
class ReadingHistoryData
  def self.call(user, challenge, start_date:, end_date:)
    scheduled = challenge.readings.where(scheduled_date: start_date..end_date).pluck(:id, :scheduled_date)
    actual = user.user_readings.where(reading_id: scheduled.map(&:first)).pluck(:reading_id, :completed_on).to_h
    freezes = challenge.streak_freezes_enabled? ? StreakFreeze.where(user: user, challenge: challenge,
      used_on_date: start_date..end_date).pluck(:used_on_date).to_set : Set.new
    days = scheduled.group_by(&:last).filter_map do |date, rows|
      frozen = freezes.include?(date)
      next unless frozen || rows.all? { |id, _| actual.key?(id) }
      { day: (date - start_date).to_i, on_time: frozen || rows.all? { |id, _| actual[id] == date }, frozen: frozen }
    end
    { total_days: [ (end_date - start_date).to_i + 1, 0 ].max, completed_days: days,
      start_date: start_date, current_day: (Time.current.in_time_zone(challenge.timezone).to_date - start_date).to_i }
  end
end
