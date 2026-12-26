require "rails_helper"

RSpec.describe ReadingHistoryData do
  let(:challenge) { create(:challenge, start_date: Date.current - 2, end_date: Date.current, streak_freezes_enabled: true) }
  let(:user) { create(:user) }
  let!(:first) { create(:reading, challenge: challenge, scheduled_date: challenge.start_date) }
  let!(:second) { create(:reading, challenge: challenge, scheduled_date: challenge.start_date) }
  def graph
    described_class.call(user, challenge, start_date: challenge.start_date, end_date: challenge.end_date)
  end

  it "uses calendar days, including gaps, and requires every scheduled chapter" do
    create(:user_reading, user: user, reading: first, completed_on: first.scheduled_date)
    expect(graph[:total_days]).to eq(3)
    expect(graph[:completed_days]).to be_empty
    create(:user_reading, user: user, reading: second, completed_on: second.scheduled_date)
    expect(graph[:completed_days]).to eq([ { day: 0, on_time: true, frozen: false } ])
  end

  it "retains protected credit after late catch-up" do
    StreakFreeze.create!(user: user, challenge: challenge, used_on_date: first.scheduled_date)
    [ first, second ].each { |reading| create(:user_reading, user: user, reading: reading, completed_on: Date.current) }
    expect(graph[:completed_days]).to eq([ { day: 0, on_time: true, frozen: true } ])
  end
end
