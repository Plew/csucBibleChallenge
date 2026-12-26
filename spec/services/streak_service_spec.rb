# frozen_string_literal: true

require "rails_helper"

RSpec.describe StreakService do
  let(:challenge) do
    create(
      :challenge,
      start_date: 10.days.ago.to_date,
      end_date: 20.days.from_now.to_date,
      streak_freezes_enabled: true,
      max_streak_freezes: 3,
      initial_streak_freezes: 1,
      freeze_milestone_interval: 7,
      freeze_comeback_grace: true,
      freeze_reward_weeks: [ 1 ]
    )
  end
  let(:user) { create(:user) }
  let!(:enrollment) { create(:user_challenge_enrollment, user: user, challenge: challenge) }

  describe "#current_streak and #apply_needed_freezes!" do
    it "protects a missed day with an available StreakFreeze and preserves OnScheduleStatistic" do
      d1 = 3.days.ago.to_date
      d2 = 2.days.ago.to_date # missed day
      d3 = 1.day.ago.to_date

      r1 = create(:reading, challenge: challenge, scheduled_date: d1, book_number: 1, chapter_number: 1)
      create(:reading, challenge: challenge, scheduled_date: d2, book_number: 1, chapter_number: 2)
      r3 = create(:reading, challenge: challenge, scheduled_date: d3, book_number: 1, chapter_number: 3)

      create(:user_reading, user: user, reading: r1, completed_on: d1)
      create(:user_reading, user: user, reading: r3, completed_on: d3)

      service = described_class.new(user, challenge)
      applied = service.apply_needed_freezes!

      expect(applied.size).to eq(1)
      expect(applied.first.used_on_date).to eq(d2)
      expect(service.current_streak).to eq(3)
      expect(service.freezes_available).to eq(0)
      expect(OnScheduleStatistic.new(user, challenge).percentage).to eq(100)
    end
  end

  describe "#process_reading_completion!" do
    it "awards +1 freeze when completing 100% of a designated freeze reward week" do
      enrollment.update!(streak_freezes_count: 1)
      week_start = challenge.start_date
      readings = (0..6).map do |offset|
        create(:reading, challenge: challenge, scheduled_date: week_start + offset.days, book_number: 1, chapter_number: offset + 1)
      end

      readings[0..5].each do |r|
        create(:user_reading, user: user, reading: r, completed_on: r.scheduled_date)
      end

      last_reading = readings.last
      create(:user_reading, user: user, reading: last_reading, completed_on: last_reading.scheduled_date)

      result = described_class.new(user, challenge).process_reading_completion!(last_reading, last_reading.scheduled_date)
      expect(result[:freeze_awarded]).to be true
      expect(enrollment.reload.streak_freezes_count).to eq(2)
    end
  end
end
