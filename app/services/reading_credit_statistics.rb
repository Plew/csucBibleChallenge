# One due-to-date contract for personal, group, admin and leaderboard statistics.
# A freeze protects every scheduled chapter on its date, independently of later catch-up.
# Actual reading counts never include protection.
class ReadingCreditStatistics
  attr_reader :challenge, :today, :through_date, :readings

  def initialize(challenge, user_ids, date_range = nil)
    @challenge = challenge
    @user_ids = user_ids.uniq
    @today = Time.current.in_time_zone(challenge.timezone).to_date
    @through_date = [ challenge.effective_stats_end_date, today ].min
    @readings = challenge.readings.where(scheduled_date: challenge.effective_stats_start_date..through_date)
    @readings = @readings.where(scheduled_date: date_range) if date_range
  end

  def scheduled_count = scheduled.size

  def by_user_id
    @by_user_id ||= begin
      completions = UserReading.where(user_id: @user_ids, reading_id: scheduled.keys)
        .pluck(:user_id, :reading_id, :completed_on).group_by(&:first)
      freezes = if challenge.streak_freezes_enabled?
        StreakFreeze.where(user_id: @user_ids, challenge_id: challenge.id, used_on_date: scheduled.values.uniq)
          .pluck(:user_id, :used_on_date).group_by(&:first)
      else
        {}
      end
      @user_ids.index_with do |id|
        actual = completions.fetch(id, []).to_h { |_, rid, date| [ rid, date ] }
        protected_dates = freezes.fetch(id, []).map(&:last).to_set
        completed = scheduled.count { |rid, date| actual.key?(rid) || protected_dates.include?(date) }
        on_target = scheduled.count { |rid, date| actual[rid] == date || protected_dates.include?(date) }
        {
          actual_completed: actual.size, completed: completed, on_target: on_target,
          scheduled: scheduled_count, completion_percentage: percentage(completed),
          on_schedule_percentage: percentage(on_target)
        }
      end
    end
  end

  private

  def scheduled
    @scheduled ||= readings.pluck(:id, :scheduled_date).to_h
  end

  def percentage(count)
    scheduled_count.zero? ? 0 : (100.0 * count / scheduled_count).floor
  end
end
