require 'rails_helper'

RSpec.describe 'Completion through today' do
  include ActiveSupport::Testing::TimeHelpers
  before { travel_to(Time.utc(2026, 9, 25, 11)) }
  after { travel_back }

  let(:challenge) { create(:challenge, start_date: Date.new(2026, 9, 24), end_date: Date.new(2026, 9, 27), timezone: 'Eastern Time (US & Canada)') }
  let(:user) { create(:user) }
  let(:group) { create(:group, challenge: challenge) }

  before { create(:user_group_enrollment, group: group, user: user) }

  def percentages
    [ UserStatistics.new(user, challenge).completion_rate,
     GroupStatistics.new(group).completion_percentage,
     ManageParticipantStatistics.new(challenge, [ user.id ]).by_user_id[user.id][:completion_percentage],
     ManageGroupStatistics.new(challenge, challenge.groups.includes(:users)).rows.first[:completion_percentage] ]
  end

  it 'is 100% halfway through when every due reading is complete, even with future readings unread' do
    readings = (24..27).map { |day| create(:reading, challenge: challenge, scheduled_date: Date.new(2026, 9, day)) }
    readings.first(2).each { |reading| create(:user_reading, user: user, reading: reading) }
    expect(percentages).to eq([ 100, 100, 100, 100 ])
  end

  it 'does not let future completions cancel a missed due reading or exceed 100%' do
    readings = (24..27).map { |day| create(:reading, challenge: challenge, scheduled_date: Date.new(2026, 9, day)) }
    readings.drop(1).each { |reading| create(:user_reading, user: user, reading: reading) }
    expect(percentages).to eq([ 50, 50, 50, 50 ])
    create(:user_reading, user: user, reading: readings.first)
    expect(percentages).to eq([ 100, 100, 100, 100 ])
  end

  it 'counts an early completion once due but never turns it into on-target credit' do
    reading = create(:reading, challenge: challenge, scheduled_date: Date.new(2026, 9, 26))
    create(:user_reading, user: user, reading: reading, completed_on: Date.new(2026, 9, 25))
    expect(percentages).to eq([ 0, 0, 0, 0 ])
    travel_to(Time.utc(2026, 9, 26, 12)) do
      expect(percentages).to eq([ 100, 100, 100, 100 ])
      expect(OnScheduleStatistic.new(user, challenge).percentage).to eq(0)
    end
  end

  it 'uses the challenge date when another application timezone has reached tomorrow' do
    readings = [ 25, 26 ].map { |day| create(:reading, challenge: challenge, scheduled_date: Date.new(2026, 9, day)) }
    create(:user_reading, user: user, reading: readings.first)
    travel_to(Time.utc(2026, 9, 26, 1)) do
      Time.use_zone('UTC') { expect(percentages).to eq([ 100, 100, 100, 100 ]) }
    end
  end
end
