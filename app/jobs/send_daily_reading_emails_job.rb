class SendDailyReadingEmailsJob < ApplicationJob
  queue_as :default

  def perform
    Challenge.where("start_date <= ? AND end_date >= ?", Date.current + 1, Date.current - 1).find_each do |challenge|
      today = Time.current.in_time_zone(challenge.timezone).to_date
      next unless (challenge.start_date..challenge.end_date).cover?(today)
      readings = challenge.readings.where(scheduled_date: today).order(:book_number, :chapter_number).to_a
      next if readings.empty?
      challenge.users.wants_daily_email.find_each do |user|
        next unless Time.current.in_time_zone(user.effective_timezone(challenge)).hour == (user.daily_email_hour || 6)
        NotificationDelivery.daily_reading(user, challenge, readings)
      end
    end
  end
end
