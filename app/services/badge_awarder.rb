# frozen_string_literal: true

class BadgeAwarder
  attr_reader :user, :challenge

  def initialize(user, challenge)
    @user = user
    @challenge = challenge
  end

  def self.revoke_unearned_halfway_badges!
    revoked_count = 0
    UserBadge.where(badge_key: "halfway_there").includes(:user, :challenge).find_each do |ub|
      awarder = new(ub.user, ub.challenge)
      unless awarder.send(:earned?, BadgeCatalog.find("halfway_there"))
        ub.destroy!
        Rails.cache.delete("stats/user_badges/#{ub.user_id}/#{ub.challenge_id}")
        revoked_count += 1
      end
    end
    revoked_count
  end

  def call
    already_earned = user.user_badges.where(challenge: challenge).pluck(:badge_key)
    newly_awarded = []

    BadgeCatalog.all.each do |badge|
      next if already_earned.include?(badge.key)
      next unless earned?(badge)

      begin
        user.user_badges.create!(challenge: challenge, badge_key: badge.key)
        newly_awarded << badge.key
      rescue ActiveRecord::RecordNotUnique
        # Race condition — already awarded by another process
      end
    end

    newly_awarded
  end

  private

  def earned?(badge)
    case badge.check_type
    when :chapters
      chapters_completed >= badge.threshold
    when :streak
      longest_streak >= badge.threshold
    when :on_time_streak
      longest_on_time_streak >= badge.threshold
    when :perfect_record
      perfect_record_days >= badge.threshold
    when :verse_likes
      verse_like_count >= badge.threshold
    when :early_reading
      early_reading_count >= badge.threshold
    when :late_reading
      late_reading_count >= badge.threshold
    when :last_minute
      last_minute_count >= badge.threshold
    when :bulk_reading
      max_readings_in_one_day >= badge.threshold
    when :returned
      longest_gap_days > badge.threshold
    when :lone_wolf
      perfect_record_days >= badge.threshold && !user_in_group?
    when :weekend_warrior
      consecutive_weekend_days >= badge.threshold
    when :catch_up
      late_reading_count_by_date >= badge.threshold
    when :completion_pct
      completion_percentage >= badge.threshold
    when :chatty_chapter
      max_messages_on_one_reading >= badge.threshold
    when :picky_liker
      readings_with_exactly_one_like >= badge.threshold
    when :conversation_starter
      started_conversations_with_replies >= badge.threshold
    when :generous_liker
      readings_with_many_likes >= badge.threshold
    when :clockwork
      max_readings_in_daily_minute_window(30) >= badge.threshold
    when :atomic_clock
      max_readings_in_daily_minute_window(15) >= badge.threshold
    when :active_readers
      max_active_readers_at_completion >= badge.threshold
    when :watchman
      successful_watchman_pokes >= badge.threshold
    when :quick_responder
      quick_poke_responses >= badge.threshold
    when :book_finisher
      completed_full_books_count >= badge.threshold
    when :finished_the_race
      total_scheduled_readings_count >= 5 && completion_percentage >= badge.threshold
    when :group_full_accord
      group_full_accord_streak >= badge.threshold
    when :first_fruits
      first_fruits_days_count >= badge.threshold
    when :saved_by_grace
      saved_by_grace_count >= badge.threshold
    else
      false
    end
  end

  def chapters_completed
    @chapters_completed ||= begin
      query = user.user_readings.joins(:reading).where(readings: { challenge_id: challenge.id })
      query = query.where("readings.scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("readings.scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      query.count
    end
  end

  def longest_streak
    @longest_streak ||= UserStatistics.new(user, challenge).longest_streak
  end

  def longest_on_time_streak
    @longest_on_time_streak ||= calculate_longest_on_time_streak
  end

  def perfect_record_days
    @perfect_record_days ||= calculate_perfect_record_days
  end

  def verse_like_count
    @verse_like_count ||= begin
      query = challenge.readings
      query = query.where("scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      reading_ids = query.pluck(:id)
      user.verse_likes.where(reading_id: reading_ids).count
    end
  end

  def challenge_tz
    @challenge_tz ||= ActiveSupport::TimeZone[challenge.timezone] || Time.zone
  end

  def reading_timestamps_in_tz
    @reading_timestamps_in_tz ||= begin
      query = user.user_readings.joins(:reading).where(readings: { challenge_id: challenge.id })
      query = query.where("readings.scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("readings.scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      query.pluck("user_readings.created_at").map { |t| t.in_time_zone(challenge_tz) }
    end
  end

  def early_reading_count
    @early_reading_count ||= reading_timestamps_in_tz.count { |t| t.hour == 5 }
  end

  def late_reading_count
    @late_reading_count ||= reading_timestamps_in_tz.count do |t|
      (t.hour == 23 && t.min >= 30) || (t.hour == 0 && t.min == 0 && t.sec == 0)
    end
  end

  def last_minute_count
    @last_minute_count ||= reading_timestamps_in_tz.count { |t| t.hour == 23 && t.min == 59 }
  end

  def max_readings_in_one_day
    @max_readings_in_one_day ||= begin
      dates = reading_timestamps_in_tz.map(&:to_date)
      return 0 if dates.empty?
      dates.tally.values.max
    end
  end

  def longest_gap_days
    @longest_gap_days ||= begin
      dates = reading_timestamps_in_tz.map(&:to_date).uniq.sort
      return 0 if dates.size < 2
      dates.each_cons(2).map { |a, b| (b - a).to_i }.max
    end
  end

  def consecutive_weekend_days
    @consecutive_weekend_days ||= begin
      # Get all weekend dates (Sat/Sun) where the user completed a reading
      weekend_dates = reading_timestamps_in_tz
        .map(&:to_date)
        .uniq
        .select { |d| d.saturday? || d.sunday? }
        .sort

      consecutive_streak(weekend_dates)
    end
  end

  def late_reading_count_by_date
    @late_reading_count_by_date ||= begin
      query = user.user_readings.joins(:reading).where(readings: { challenge_id: challenge.id })
      query = query.where("readings.scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("readings.scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      query.where("DATE(user_readings.completed_on) > readings.scheduled_date").count
    end
  end

  def completion_percentage
    @completion_percentage ||= begin
      query = challenge.readings
      query = query.where("scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      total_scheduled = query.count
      total_scheduled.zero? ? 0 : (chapters_completed.to_f / total_scheduled * 100).floor
    end
  end

  def user_in_group?
    return @user_in_group if defined?(@user_in_group)

    challenge_group_ids = challenge.groups.pluck(:id)
    @user_in_group = challenge_group_ids.any? &&
      UserGroupEnrollment.where(user: user, group_id: challenge_group_ids).exists?
  end

  def max_messages_on_one_reading
    @max_messages_on_one_reading ||= begin
      query = challenge.readings
      query = query.where("scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      reading_ids = query.pluck(:id)
      counts = VerseMessage.where(user: user, reading_id: reading_ids)
        .group(:reading_id).count
      counts.values.max || 0
    end
  end

  def readings_with_exactly_one_like
    @readings_with_exactly_one_like ||= begin
      query = challenge.readings
      query = query.where("scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      reading_ids = query.pluck(:id)
      counts = user.verse_likes.where(reading_id: reading_ids)
        .group(:reading_id).count
      counts.values.count { |c| c == 1 }
    end
  end

  def readings_with_many_likes
    @readings_with_many_likes ||= begin
      query = challenge.readings
      query = query.where("scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      reading_ids = query.pluck(:id)
      counts = user.verse_likes.where(reading_id: reading_ids)
        .group(:reading_id).count
      counts.values.count { |c| c > 10 }
    end
  end

  def started_conversations_with_replies
    @started_conversations_with_replies ||= begin
      query = challenge.readings
      query = query.where("scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      reading_ids = query.pluck(:id)
      # Find verses where this user left a message
      user_verse_keys = VerseMessage.where(user: user, reading_id: reading_ids)
        .pluck(:reading_id, :verse_number)
        .map { |r, v| [ r, v ] }
        .uniq

      user_verse_keys.count do |reading_id, verse_number|
        total = VerseMessage.where(reading_id: reading_id, verse_number: verse_number).count
        total >= 5
      end
    end
  end

  def calculate_longest_on_time_streak
    # Get dates where reading was completed on its scheduled date, sorted
    query = user.user_readings.joins(:reading).where(readings: { challenge_id: challenge.id })
    query = query.where("readings.scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
    query = query.where("readings.scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
    on_time_dates = query
      .where("DATE(user_readings.completed_on) = readings.scheduled_date")
      .pluck("readings.scheduled_date")
      .uniq
      .sort

    consecutive_streak(on_time_dates)
  end

  def calculate_perfect_record_days
    # Longest consecutive span of days where ALL readings were completed on time
    current_date = Time.current.in_time_zone(challenge.timezone).to_date
    effective_end = challenge.stats_end_date.present? ? [ challenge.stats_end_date, current_date ].min : current_date
    return 0 if challenge.stats_start_date.present? && effective_end < challenge.stats_start_date

    readings_query = challenge.readings.where("scheduled_date <= ?", effective_end)
    readings_query = readings_query.where("scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
    readings_by_date = readings_query.order(:scheduled_date).group_by(&:scheduled_date)

    query = user.user_readings.joins(:reading).where(readings: { challenge_id: challenge.id })
    query = query.where("readings.scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
    query = query.where("readings.scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
    completed_reading_ids = query
      .where("DATE(user_readings.completed_on) = readings.scheduled_date")
      .pluck(:reading_id)
      .to_set

    max_days = 0
    current_run = 0

    readings_by_date.each do |_date, readings|
      if readings.all? { |r| completed_reading_ids.include?(r.id) }
        current_run += 1
        max_days = [ max_days, current_run ].max
      else
        current_run = 0
      end
    end

    max_days
  end

  def consecutive_streak(sorted_dates)
    return 0 if sorted_dates.empty?

    max_streak = 0
    current_streak = 0
    prev_date = nil

    sorted_dates.each do |date|
      if prev_date && date == prev_date + 1.day
        current_streak += 1
      else
        current_streak = 1
      end
      max_streak = [ max_streak, current_streak ].max
      prev_date = date
    end

    max_streak
  end

  BIBLE_BOOK_CHAPTER_COUNTS = {
    1 => 50, 2 => 40, 3 => 27, 4 => 36, 5 => 34, 6 => 24, 7 => 21, 8 => 4,
    9 => 31, 10 => 24, 11 => 22, 12 => 25, 13 => 29, 14 => 36, 15 => 10, 16 => 13,
    17 => 10, 18 => 42, 19 => 150, 20 => 31, 21 => 12, 22 => 8, 23 => 66, 24 => 52,
    25 => 5, 26 => 48, 27 => 12, 28 => 14, 29 => 3, 30 => 9, 31 => 1, 32 => 4,
    33 => 7, 34 => 3, 35 => 3, 36 => 3, 37 => 2, 38 => 14, 39 => 4,
    40 => 28, 41 => 16, 42 => 24, 43 => 21, 44 => 28, 45 => 16, 46 => 16, 47 => 13,
    48 => 6, 49 => 6, 50 => 4, 51 => 4, 52 => 5, 53 => 3, 54 => 6, 55 => 4,
    56 => 3, 57 => 1, 58 => 13, 59 => 5, 60 => 5, 61 => 3, 62 => 5, 63 => 1,
    64 => 1, 65 => 1, 66 => 22
  }.freeze

  # Maximum number of distinct days where the user logged a reading within a sliding `window_minutes`-minute time-of-day window
  def max_readings_in_daily_minute_window(window_minutes)
    timestamps = reading_timestamps_in_tz
    return 0 if timestamps.empty?

    # Group by date and record minutes-since-midnight (0..1439) for each reading
    minutes_by_date = Hash.new { |h, k| h[k] = [] }
    timestamps.each do |t|
      minutes_by_date[t.to_date] << (t.hour * 60 + t.min)
    end
    return 0 if minutes_by_date.size < 2

    all_candidate_starts = minutes_by_date.values.flatten.uniq.sort
    max_days = 0

    all_candidate_starts.each do |start_min|
      end_min = start_min + window_minutes
      matching_days = minutes_by_date.count do |_date, mins|
        mins.any? do |m|
          if end_min < 1440
            m >= start_min && m <= end_min
          else
            m >= start_min || m <= (end_min % 1440)
          end
        end
      end
      max_days = [ max_days, matching_days ].max
    end

    max_days
  end

  def max_active_readers_at_completion
    @max_active_readers_at_completion ||= begin
      query = user.user_readings.joins(:reading).where(readings: { challenge_id: challenge.id })
      query = query.where("readings.scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("readings.scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      query.maximum(:active_readers_at_completion).to_i
    end
  end

  # Number of times this user poked a group member (after 9 PM) who then completed that day's reading on time
  def successful_watchman_pokes
    @successful_watchman_pokes ||= begin
      pokes = Poke.where(poker_id: user.id, challenge_id: challenge.id).to_a
      return 0 if pokes.empty?

      poked_dates = pokes.map(&:poked_on).uniq
      readings_by_date = challenge.readings.where(scheduled_date: poked_dates).pluck(:scheduled_date, :id)
                                  .each_with_object(Hash.new { |h, k| h[k] = [] }) { |(d, id), h| h[d] << id }

      pokes.count do |poke|
        day_reading_ids = readings_by_date[poke.poked_on]
        next false if day_reading_ids.empty?

        UserReading.where(
          user_id: poke.pokee_id,
          reading_id: day_reading_ids,
          completed_on: poke.poked_on
        ).where("created_at >= ?", poke.created_at).exists?
      end
    end
  end

  # Number of times this user was poked and completed the day's reading within 30 minutes of the poke
  def quick_poke_responses
    @quick_poke_responses ||= begin
      pokes = Poke.where(pokee_id: user.id, challenge_id: challenge.id).to_a
      return 0 if pokes.empty?

      poked_dates = pokes.map(&:poked_on).uniq
      readings_by_date = challenge.readings.where(scheduled_date: poked_dates).pluck(:scheduled_date, :id)
                                  .each_with_object(Hash.new { |h, k| h[k] = [] }) { |(d, id), h| h[d] << id }

      pokes.count do |poke|
        day_reading_ids = readings_by_date[poke.poked_on]
        next false if day_reading_ids.empty?

        UserReading.where(
          user_id: user.id,
          reading_id: day_reading_ids,
          completed_on: poke.poked_on
        ).where("created_at >= ? AND created_at <= ?", poke.created_at, poke.created_at + 30.minutes).exists?
      end
    end
  end

  def completed_full_books_count
    @completed_full_books_count ||= begin
      scheduled_by_book = challenge.readings.group(:book_number).distinct.count(:chapter_number)
      return 0 if scheduled_by_book.empty?

      completed_by_book = user.user_readings.joins(:reading)
                              .where(readings: { challenge_id: challenge.id })
                              .group("readings.book_number")
                              .distinct
                              .count("readings.chapter_number")

      scheduled_by_book.count do |book_num, scheduled_chapters|
        canonical_total = BIBLE_BOOK_CHAPTER_COUNTS[book_num] || scheduled_chapters
        scheduled_chapters >= canonical_total && (completed_by_book[book_num] || 0) >= scheduled_chapters
      end
    end
  end

  def total_scheduled_readings_count
    @total_scheduled_readings_count ||= begin
      query = challenge.readings
      query = query.where("scheduled_date >= ?", challenge.stats_start_date) if challenge.stats_start_date.present?
      query = query.where("scheduled_date <= ?", challenge.stats_end_date) if challenge.stats_end_date.present?
      query.count
    end
  end

  # Longest consecutive streak of days where 100% of user's group (with 4+ members) read on time
  def group_full_accord_streak
    @group_full_accord_streak ||= begin
      group = user.groups.find_by(challenge_id: challenge.id)
      return 0 unless group

      member_ids = group.users.pluck(:id)
      return 0 if member_ids.size < 4

      current_date = Time.current.in_time_zone(challenge.timezone).to_date
      effective_end = [ challenge.effective_stats_end_date, current_date ].min
      effective_start = challenge.effective_stats_start_date
      return 0 if effective_end < effective_start

      scheduled_dates = challenge.readings
        .where(scheduled_date: effective_start..effective_end)
        .order(:scheduled_date)
        .pluck(:scheduled_date)
        .uniq
      return 0 if scheduled_dates.empty?

      on_time_by_date = UserReading.joins(:reading)
        .where(user_id: member_ids, readings: { challenge_id: challenge.id, scheduled_date: effective_start..effective_end })
        .where("DATE(user_readings.completed_on) = readings.scheduled_date")
        .group("readings.scheduled_date")
        .distinct
        .count(:user_id)

      max_run = 0
      curr = 0
      scheduled_dates.each do |d|
        if (on_time_by_date[d] || 0) >= member_ids.size
          curr += 1
          max_run = [ max_run, curr ].max
        else
          curr = 0
        end
      end
      max_run
    end
  end

  # Count of scheduled reading days where this user was the first person in the challenge (with >=2 participants) to complete the reading on time
  def first_fruits_days_count
    @first_fruits_days_count ||= begin
      return 0 if challenge.user_challenge_enrollments.count < 2

      reading_ids = challenge.readings.where(scheduled_date: challenge.stats_date_range).pluck(:id)
      return 0 if reading_ids.empty?

      UserReading.joins(:reading)
        .where(user_id: user.id, reading_id: reading_ids)
        .where("DATE(user_readings.completed_on) = readings.scheduled_date")
        .where(
          "NOT EXISTS (" \
          "SELECT 1 FROM user_readings ur2 " \
          "WHERE ur2.reading_id = user_readings.reading_id " \
          "AND DATE(ur2.completed_on) = readings.scheduled_date " \
          "AND (ur2.created_at < user_readings.created_at OR (ur2.created_at = user_readings.created_at AND ur2.id < user_readings.id))" \
          ")"
        )
        .count
    end
  end

  # Count of times a Streak Freeze protected day D and the user completed day D+1 (or the next scheduled reading date) on time
  def saved_by_grace_count
    @saved_by_grace_count ||= begin
      frozen_dates = StreakFreeze.where(user_id: user.id, challenge_id: challenge.id).pluck(:used_on_date).sort
      return 0 if frozen_dates.empty?

      scheduled_dates = challenge.readings.where(scheduled_date: challenge.stats_date_range).order(:scheduled_date).pluck(:scheduled_date).uniq
      on_time_set = user.user_readings.joins(:reading)
        .where(readings: { challenge_id: challenge.id })
        .where("DATE(user_readings.completed_on) = readings.scheduled_date")
        .pluck("readings.scheduled_date")
        .map { |d| d.is_a?(Date) ? d : Date.parse(d.to_s) }
        .to_set

      frozen_dates.count do |f_date|
        next_scheduled = scheduled_dates.find { |d| d > f_date }
        next_scheduled && on_time_set.include?(next_scheduled)
      end
    end
  end
end
