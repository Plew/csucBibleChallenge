require 'rails_helper'

RSpec.describe 'Reading credit from check-in to reports', type: :request do
  include ActiveSupport::Testing::TimeHelpers
  before { travel_to(Time.utc(2026, 9, 25, 11)) }
  after { travel_back }

  it 'awards completion for early and late reading without awarding on-target credit' do
    user = create(:user)
    challenge = create(:challenge, creator: user, start_date: Date.new(2026, 9, 24), end_date: Date.new(2026, 9, 27), timezone: 'Eastern Time (US & Canada)')
    enrollment = create(:user_challenge_enrollment, user: user, challenge: challenge)
    group = create(:group, challenge: challenge, creator: user)
    create(:user_group_enrollment, group: group, user: user)
    readings = (24..27).map { |day| create(:reading, challenge: challenge, scheduled_date: Date.new(2026, 9, day)) }
    login_via_session(user)
    # Yesterday (late), today (on time), tomorrow (early); one remains unread.
    readings.first(3).each { |reading| post user_readings_path, params: { reading_id: reading.id } }
    expect(user.user_readings.pluck(:completed_on).uniq).to eq([ Date.new(2026, 9, 25) ])

    expect(UserStatistics.new(user, challenge).completion_rate).to eq(100)
    # These pre-existing legacy/API fields measure the whole plan; their
    # contracts are unchanged by this check-in fix.
    expect(UserChallengeStats.new(user, challenge).completion_percentage).to eq(75)
    expect(GroupStatistics.new(group).completion_percentage).to eq(100)
    expect(GroupChallengeStats.new(group, challenge).completion_percentage).to eq(75)
    expect(OnScheduleStatistic.new(user, challenge).percentage).to eq(50)
    expect(OnScheduleStatistic.batch_percentages([ user.id ], challenge)[user.id]).to eq(50)
    expect(GroupStatistics.new(group).on_schedule_percentage).to eq(50)
    expect(ManageParticipantStatistics.new(challenge, [ user.id ]).by_user_id[user.id]).to include(completion_percentage: 100, on_schedule_percentage: 50, missing_readings: 0, caught_up: true, completed_readings: 2)
    expect(TopReadersStatistics.call(challenge: challenge).first).to include(completion_percentage: 100, on_schedule_percentage: 50)
    expect(GroupReport.new(challenge, group).as_json[:stats]).to include(completion_percentage: 100, on_schedule_percentage: 50)
    expect(ParticipantReport.new(challenge, enrollment).as_json[:stats][:completion_rate]).to eq(0.75)
    expect(ChallengeReport.new(challenge).as_json[:stats][:completion_rate]).to eq(0.75)

    [ challenge_manage_users_path(challenge), challenge_manage_groups_path(challenge) ].each do |path|
      get path
      expect(response).to have_http_status(:success)
      expect(response.body).to include('100%', '50%')
    end
    [ challenge_manage_users_path(challenge, format: :csv), challenge_manage_groups_path(challenge, format: :csv) ].each do |path|
      get path
      row = CSV.parse(response.body, headers: true).first
      expect(row['Completion %']).to eq('100')
      expect(row['On Target %']).to eq('50')
    end

    challenge.regenerate_api_key!
    headers = { 'Authorization' => "Bearer #{challenge.api_key}" }
    get report_api_v1_challenge_group_path(challenge, group), headers: headers
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['stats']).to include('completion_percentage' => 100, 'on_schedule_percentage' => 50)
    get api_v1_challenge_participant_path(challenge, user), headers: headers
    expect(response.parsed_body['stats']['completion_rate']).to eq(0.75)
    expect(response.parsed_body['reading_history'].map { |row| row['completed_on'] }.uniq).to eq([ '2026-09-25' ])
    get report_api_v1_challenge_path(challenge), headers: headers
    expect(response.parsed_body['stats']['completion_rate']).to eq(0.75)

    travel_to(Time.utc(2026, 9, 26, 12)) do
      # Tomorrow is now due; the early check-in must remain off target.
      expect(OnScheduleStatistic.new(user, challenge).percentage).to eq(33)
      expect(GroupStatistics.new(group).on_schedule_percentage).to eq(33)
      expect(UserStatistics.new(user, challenge).completion_rate).to eq(100)
    end
  end
end
