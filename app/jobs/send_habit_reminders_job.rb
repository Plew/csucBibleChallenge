class SendHabitRemindersJob < ApplicationJob
  include ApplicationHelper
  queue_as :default

  def perform
    Challenge.where("start_date <= ? AND end_date >= ?", Date.current + 1, Date.current - 1).find_each do |challenge|
      today = Time.current.in_time_zone(challenge.timezone).to_date
      next unless (challenge.start_date..challenge.end_date).cover?(today)
      readings = challenge.readings.where(scheduled_date: today).order(:book_number, :chapter_number).to_a
      next if readings.empty?
      ids = readings.map(&:id)
      completed = UserReading.where(reading_id: ids).group(:user_id).count
      title = readings.map { |r| "#{book_number_to_name(r.book_number)} #{r.chapter_number}" }.join(", ")
      challenge.users.find_each do |user|
        next if completed.fetch(user.id, 0) == ids.size
        hour = Time.current.in_time_zone(user.effective_timezone(challenge)).hour
        if hour == (user.evening_reminder_hour || 20)
          streak = StreakService.new(user, challenge).current_streak(as_of: today)
          last = user.user_readings.joins(:reading).where(readings: { challenge_id: challenge.id }).maximum(:completed_on)
          if streak.positive?
            notify(user, challenge, readings, "streak", "Keep your #{streak}-day streak", "Read #{title} before the challenge day ends.", title, streak: streak)
          elsif last && [ 2, 5 ].include?((today - last).to_i)
            notify(user, challenge, readings, "comeback", "A fresh start", "Jump back in with #{title}.", title)
          end
          group = user.groups.find_by(challenge_id: challenge.id)
          if group
            members = group.users.pluck(:id)
            done = members.count { |id| completed.fetch(id, 0) == ids.size }
            if done.positive? && members.size > 1
              notify(user, challenge, readings, "group", "#{group.name} is reading", "#{done}/#{members.size} members completed #{title}.", title,
                group_id: group.id, checked_in_count: done, total_members: members.size)
            end
          end
        elsif user.smart_reminder_enabled? && hour == user.typical_reading_hour(challenge)
          notify(user, challenge, readings, "smart", "Ready for #{title}?", "It's around your usual reading time.", title)
        end
      end
    end
  end

  private

  def notify(user, challenge, readings, kind, title, body, reading_title, **data)
    date = readings.first.scheduled_date
    expiry = date.in_time_zone(challenge.timezone).end_of_day
    path = Rails.application.routes.url_helpers.reading_path(challenge_id: challenge.id, date: date, reading_id: readings.first.id)
    wants_push = case kind
    when "smart" then user.smart_reminder_enabled?
    when "group" then user.group_reminder_push?
    else user.streak_reminder_push?
    end
    if wants_push
      NotificationDelivery.push(user: user, challenge: challenge, kind: kind, key: date, expires_at: expiry,
        title: title, body: body, path: path, tag: "#{kind}-#{challenge.id}-#{date}")
    end
    wants_email = kind == "group" ? user.group_reminder_email? : kind != "smart" && user.streak_reminder_email?
    if wants_email
      NotificationDelivery.reserve(user: user, challenge: challenge, kind: kind, key: date, channel: "email", expires_at: expiry,
        payload: data.merge(reading_id: readings.first.id, reading_title: reading_title))
    end
  end
end
