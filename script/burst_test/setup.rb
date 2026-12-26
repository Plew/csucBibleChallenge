raise "Not isolated" unless ENV["ISOLATED_BURST"] == "yes"
raise "Wrong database" unless ApplicationRecord.connection_db_config.database == "/app/storage/burst.sqlite3"
# Isolate queued historical work on the disposable copy; retain its table counts in the report.
connection = ApplicationRecord.connection
before = { users: User.count, check_ins: UserReading.count, verses: Verse.count }

File.write("/burst/migration-summary.json", { before_fixture: before,
  integrity: connection.select_values("PRAGMA integrity_check"),
  foreign_key_violations: connection.select_all("PRAGMA foreign_key_check").length,
  email_opt_out_violations: User.where(daily_email: false).where("streak_reminder_email = ? OR group_reminder_email = ?", true, true).count,
  queue_database: SolidQueue::Job.connection_db_config.database }.to_json)
# Do not execute historical real-account jobs during the synthetic benchmark.
SolidQueue::Job.delete_all
SolidQueue::Process.delete_all
owner = User.create!(username: "burst_owner", email: "owner@example.invalid", password: "Synthetic-password-123", daily_email: false)
if ENV["BURST_CHALLENGE_ID"].present?
  challenge = Challenge.find(ENV.fetch("BURST_CHALLENGE_ID"))
  date = Time.current.in_time_zone(challenge.timezone).to_date
  readings = challenge.readings.where(scheduled_date: date).order(:book_number, :chapter_number).to_a
  raise "Selected challenge has no reading today" if readings.empty?
else
  challenge = Challenge.create!(creator: owner, name: "Synthetic burst challenge", start_date: Date.current,
    end_date: Date.current + 29, timezone: "UTC")
  date = Date.current
  readings = (1..30).map do |chapter|
    Reading.create!(challenge: challenge, scheduled_date: date + chapter - 1, book_number: 1, chapter_number: chapter)
  end
end
31.times do |index|
  next if Verse.exists?(version: "ESV", book_number: 1, chapter_number: 1, verse_number: index + 1)
  Verse.create!(version: "ESV", book_number: 1, chapter_number: 1, verse_number: index + 1,
    verse_text: "Synthetic reading content for isolated performance testing. " * 3)
end
groups = ENV.fetch("BURST_GROUPS", "40").to_i.times.map { |n| Group.create!(challenge: challenge, creator: owner, name: "Synthetic group #{n + 1}") }
# New synthetic accounts receive a fake subscribed device, solely to exercise fan-out.
# No requests can leave the container (--network none), and the provider is stubbed.
File.write("/app/tmp/fixture.json", { challenge_id: challenge.id, reading_id: readings.first.id,
  group_tokens: groups.map(&:token), date: date.iso8601 }.to_json)
puts "Synthetic fixture ready; existing data retained, historical queued jobs isolated."
