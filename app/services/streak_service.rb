# frozen_string_literal: true

class StreakService
  MILESTONES = [ 3, 7, 14, 21, 30, 50, 75, 100 ].freeze

  attr_reader :user, :challenge

  def initialize(user, challenge)
    @user = user
    @challenge = challenge
  end

  def current_streak(as_of: current_date)
    return 0 unless user && challenge

    scheduled = scheduled_dates_up_to(as_of)
    return 0 if scheduled.empty?

    satisfied = on_time_dates | frozen_dates
    streak = 0

    scheduled.reverse_each.with_index do |date, idx|
      if satisfied.include?(date)
        streak += 1
      elsif idx == 0 && date == as_of
        # Today's reading hasn't been completed yet; don't break yesterday's streak
        next
      else
        break
      end
    end

    streak
  end

  def pure_on_time_streak(as_of: current_date)
    return 0 unless user && challenge

    scheduled = scheduled_dates_up_to(as_of)
    return 0 if scheduled.empty?

    on_time = on_time_dates
    streak = 0

    scheduled.reverse_each.with_index do |date, idx|
      if on_time.include?(date)
        streak += 1
      elsif idx == 0 && date == as_of
        next
      else
        break
      end
    end

    streak
  end

  def longest_streak
    return 0 unless user && challenge

    scheduled = scheduled_dates_up_to(current_date)
    if scheduled.empty?
      return fallback_consecutive_completed_dates_streak
    end

    satisfied = on_time_dates | frozen_dates
    max_streak = 0
    running = 0

    scheduled.each do |date|
      if satisfied.include?(date)
        running += 1
        max_streak = [ max_streak, running ].max
      else
        running = 0
      end
    end

    max_streak
  end

  def freezes_available
    return 0 unless challenge&.streak_freezes_enabled? && enrollment

    enrollment.streak_freezes_count.to_i
  end

  def max_freezes
    return 0 unless challenge&.streak_freezes_enabled?

    challenge.max_streak_freezes.to_i
  end

  def freezes_used_count
    return 0 unless user && challenge

    frozen_dates.size
  end

  # Automatically consumes available streak freezes for recently missed scheduled reading days
  # where the user had an active streak going into the missed day.
  def apply_needed_freezes!(up_to_date: current_date - 1.day)
    return [] unless user && challenge&.streak_freezes_enabled? && enrollment
    return [] if enrollment.streak_freezes_count.to_i <= 0

    scheduled = scheduled_dates_up_to(up_to_date)
    return [] if scheduled.empty?

    on_time = on_time_dates
    frozen = frozen_dates.dup
    applied = []
    running_streak = 0

    enrollment.with_lock do
      scheduled.each do |date|
        if on_time.include?(date) || frozen.include?(date)
          running_streak += 1
        elsif running_streak > 0 && enrollment.streak_freezes_count.to_i > 0 && (up_to_date - date).to_i <= 7
          created = false
          begin
            freeze_record = StreakFreeze.find_or_create_by!(
              user: user,
              challenge: challenge,
              used_on_date: date
            ) do |sf|
              sf.reason = "auto_shield"
              created = true
            end
          rescue ActiveRecord::RecordNotUnique
            freeze_record = StreakFreeze.find_by!(user: user, challenge: challenge, used_on_date: date)
            created = false
          end

          if created
            enrollment.update!(streak_freezes_count: [ enrollment.streak_freezes_count - 1, 0 ].max)
            applied << freeze_record
          end

          frozen.add(date)
          @frozen_dates = frozen
          running_streak += 1
        else
          running_streak = 0
        end
      end
    end

    applied
  end

  # Called when a user logs a reading completion.
  # Applies any needed freezes for yesterday, computes the updated streak, and awards any earned freezes.
  def process_reading_completion!(reading, completed_on)
    return {} unless user && challenge

    apply_needed_freezes!(up_to_date: current_date - 1.day)
    reset_memoized_dates!

    streak = current_streak(as_of: current_date)
    on_time = (completed_on == reading.scheduled_date)
    milestone_reached = (on_time && MILESTONES.include?(streak)) ? streak : nil

    freeze_awarded = false
    freeze_award_reason = nil

    if on_time && challenge.streak_freezes_enabled? && enrollment
      freeze_awarded, freeze_award_reason = evaluate_and_award_freezes!(reading, streak)
    end

    {
      current_streak: streak,
      milestone_reached: milestone_reached,
      freeze_awarded: freeze_awarded,
      freeze_award_reason: freeze_award_reason,
      freezes_available: freezes_available,
      max_freezes: max_freezes,
      freeze_week_progress: freeze_week_progress(as_of: current_date)
    }
  end

  # Progress in the currently active Designated Freeze Reward Week (if any)
  def freeze_week_progress(as_of: current_date)
    return nil unless challenge&.streak_freezes_enabled?

    active_week = challenge.active_freeze_reward_week(as_of)
    return nil unless active_week

    week_readings = challenge.readings.where(scheduled_date: active_week[:start_date]..active_week[:end_date])
    total_days = week_readings.count
    return nil if total_days.zero?

    completed_on_time = user.user_readings
      .joins(:reading)
      .where(reading_id: week_readings.select(:id))
      .where("DATE(user_readings.completed_on) = readings.scheduled_date")
      .count

    already_rewarded = enrollment&.awarded_freeze_weeks_list&.include?(active_week[:week_number].to_s) || false

    {
      week_number: active_week[:week_number],
      label: active_week[:label],
      start_date: active_week[:start_date],
      end_date: active_week[:end_date],
      completed_days: completed_on_time,
      total_days: total_days,
      already_rewarded: already_rewarded
    }
  end

  # Batch calculation of current streaks for multiple users to avoid N+1 queries
  def self.batch_current_streaks(user_ids, challenge)
    return {} if user_ids.blank? || challenge.nil?

    user_ids = user_ids.uniq
    as_of = Time.current.in_time_zone(challenge.timezone).to_date
    effective_start = challenge.effective_stats_start_date
    effective_end = [ challenge.effective_stats_end_date, as_of ].min
    return user_ids.index_with { 0 } if effective_end < effective_start

    scheduled = challenge.readings
      .where(scheduled_date: effective_start..effective_end)
      .order(:scheduled_date)
      .pluck(:scheduled_date)
      .uniq

    return user_ids.index_with { 0 } if scheduled.empty?

    scheduled_counts = challenge.readings.where(scheduled_date: effective_start..effective_end).group(:scheduled_date).count

    on_time_rows = UserReading
      .joins(:reading)
      .where(user_id: user_ids, readings: { challenge_id: challenge.id, scheduled_date: effective_start..effective_end })
      .where("DATE(user_readings.completed_on) = readings.scheduled_date")
      .group(:user_id, "readings.scheduled_date").count

    satisfied_by_user = Hash.new { |h, k| h[k] = Set.new }
    on_time_rows.each do |(uid, s_date), count|
      date = s_date.is_a?(Date) ? s_date : Date.parse(s_date.to_s)
      satisfied_by_user[uid].add(date) if count == scheduled_counts[date]
    end

    if challenge.streak_freezes_enabled?
      freeze_rows = StreakFreeze
        .where(user_id: user_ids, challenge_id: challenge.id, used_on_date: effective_start..effective_end)
        .pluck(:user_id, :used_on_date)
      freeze_rows.each do |uid, f_date|
        satisfied_by_user[uid].add(f_date.is_a?(Date) ? f_date : Date.parse(f_date.to_s))
      end
    end

    reversed_scheduled = scheduled.reverse
    user_ids.each_with_object({}) do |uid, result|
      user_satisfied = satisfied_by_user[uid]
      streak = 0
      reversed_scheduled.each_with_index do |date, idx|
        if user_satisfied.include?(date)
          streak += 1
        elsif idx == 0 && date == as_of
          next
        else
          break
        end
      end
      result[uid] = streak
    end
  end

  private

  def enrollment
    @enrollment ||= user.user_challenge_enrollments.find_by(challenge_id: challenge.id)
  end

  def current_date
    @current_date ||= Time.current.in_time_zone(challenge.timezone).to_date
  end

  def scheduled_dates_up_to(date)
    effective_start = challenge.effective_stats_start_date
    effective_end = [ challenge.effective_stats_end_date, date ].min
    return [] if effective_end < effective_start

    challenge.readings
      .where(scheduled_date: effective_start..effective_end)
      .order(:scheduled_date)
      .pluck(:scheduled_date)
      .uniq
  end

  def on_time_dates
    @on_time_dates ||= begin
      scheduled = challenge.readings.where(scheduled_date: challenge.stats_date_range).group(:scheduled_date).count
      completed = user.user_readings.joins(:reading)
        .where(readings: { challenge_id: challenge.id, scheduled_date: challenge.stats_date_range })
        .where("DATE(user_readings.completed_on) = readings.scheduled_date")
        .group("readings.scheduled_date").count
      completed.filter_map { |date, count| date if count == scheduled[date] }.to_set
    end
  end

  def frozen_dates
    @frozen_dates ||= if challenge.streak_freezes_enabled?
      StreakFreeze.where(user_id: user.id, challenge_id: challenge.id)
                  .pluck(:used_on_date)
                  .to_set
    else
      Set.new
    end
  end

  def reset_memoized_dates!
    @on_time_dates = nil
    @frozen_dates = nil
    @enrollment = nil
  end

  def evaluate_and_award_freezes!(reading, streak)
    max_cap = challenge.max_streak_freezes.to_i

    enrollment.with_lock do
      current_count = enrollment.streak_freezes_count.to_i

      # 1. Designated Freeze Week (100% Weekly Completion = +1 Freeze)
      week_info = challenge.all_challenge_weeks.find do |w|
        reading.scheduled_date >= w[:start_date] && reading.scheduled_date <= w[:end_date]
      end
      if week_info && week_info[:designated] && !enrollment.awarded_freeze_weeks_list.include?(week_info[:week_number].to_s)
        week_reading_ids = challenge.readings.where(scheduled_date: week_info[:start_date]..week_info[:end_date]).pluck(:id)
        if week_reading_ids.any?
          on_time_in_week = user.user_readings
            .joins(:reading)
            .where(reading_id: week_reading_ids)
            .where("DATE(user_readings.completed_on) = readings.scheduled_date")
            .count
          if on_time_in_week >= week_reading_ids.size
            new_weeks = (enrollment.awarded_freeze_weeks_list + [ week_info[:week_number].to_s ]).uniq
            new_count = [ current_count + 1, max_cap ].min
            enrollment.update!(
              streak_freezes_count: new_count,
              awarded_freeze_weeks: new_weeks
            )
            return [ true, "100% in #{week_info[:label]}! (+1 Streak Freeze)" ]
          end
        end
      end

      # 2. Milestone Refill (every N streak days)
      interval = challenge.freeze_milestone_interval.to_i
      if interval > 0 && streak > 0 && (streak % interval).zero? && !enrollment.awarded_freeze_milestones_list.include?(streak)
        new_milestones = (enrollment.awarded_freeze_milestones_list + [ streak ]).uniq
        if current_count < max_cap
          enrollment.update!(
            streak_freezes_count: [ current_count + 1, max_cap ].min,
            awarded_freeze_milestones: new_milestones
          )
          return [ true, "#{streak}-Day Streak Milestone! (+1 Streak Freeze)" ]
        else
          enrollment.update!(awarded_freeze_milestones: new_milestones)
        end
      end

      # 3. Comeback Grace for struggling readers with 0 freezes who missed a day in the last 7 days
      if challenge.freeze_comeback_grace? && current_count.zero? && max_cap > 0
        week_num = week_info ? week_info[:week_number] : (((reading.scheduled_date - challenge.start_date).to_i / 7) + 1)
        comeback_week_key = "w#{week_num}"
        if enrollment.last_comeback_grace_week != comeback_week_key
          past_window = (reading.scheduled_date - 7.days)..(reading.scheduled_date - 1.day)
          past_scheduled = challenge.readings.where(scheduled_date: past_window).pluck(:scheduled_date).uniq
          missed_recent = past_scheduled.any? { |d| !on_time_dates.include?(d) && !frozen_dates.include?(d) }
          if missed_recent
            enrollment.update!(
              streak_freezes_count: 1,
              last_comeback_grace_week: comeback_week_key
            )
            return [ true, "Comeback Grace Shield! (+1 Streak Freeze)" ]
          end
        end
      end
    end

    [ false, nil ]
  end

  def fallback_consecutive_completed_dates_streak
    dates = user.user_readings.joins(:reading)
                .where(readings: { challenge_id: challenge.id, scheduled_date: challenge.stats_date_range })
                .pluck(:completed_on).uniq.sort
    max_streak = 0
    curr = 0
    prev = nil
    dates.each do |d|
      curr = (prev && d == prev + 1.day) ? curr + 1 : 1
      max_streak = [ max_streak, curr ].max
      prev = d
    end
    max_streak
  end
end
