require 'rails_helper'

RSpec.describe UserReadingsController, type: :controller do
  before { travel_to(Time.utc(2026, 9, 25, 11)) }
  after { travel_back }

  let(:user) { create(:user) }
  let(:challenge) { create(:challenge, start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 31), timezone: 'Eastern Time (US & Canada)') }

  before do
    session[:user_id] = user.id
    create(:user_challenge_enrollment, user: user, challenge: challenge)
  end

  { 'early' => 10, 'on time' => 0, 'late' => -1 }.each do |timing, offset|
    it "records #{timing} reading on the actual date, ignoring client-supplied completion dates" do
      today = Time.current.in_time_zone(challenge.timezone).to_date
      reading = create(:reading, challenge: challenge, scheduled_date: today + offset)
      expect {
        post :create, params: { reading_id: reading.id, date: reading.scheduled_date, completed_on: reading.scheduled_date }
      }.to change(UserReading, :count).by(1)
      expect(user.user_readings.find_by!(reading: reading).completed_on).to eq(today)
      expect(UserStatistics.new(user, challenge).completion_rate).to eq(offset.positive? ? 0 : 100)
      expect(OnScheduleStatistic.new(user, challenge).percentage).to eq(offset.zero? ? 100 : 0)
      expect(response).to redirect_to(reading_path(date: reading.scheduled_date))
    end
  end

  [ [ Time.utc(2026, 9, 25, 3, 59, 59), Date.new(2026, 9, 24) ],
    [ Time.utc(2026, 9, 25, 4), Date.new(2026, 9, 25) ],
    [ Time.utc(2026, 1, 25, 4, 59, 59), Date.new(2026, 1, 24) ],
    [ Time.utc(2026, 1, 25, 5), Date.new(2026, 1, 25) ],
    [ Time.utc(2026, 3, 8, 7), Date.new(2026, 3, 8) ],
    [ Time.utc(2026, 11, 1, 6), Date.new(2026, 11, 1) ] ].each do |instant, local_date|
    it "uses the Eastern date at #{instant.iso8601}" do
      travel_to(instant) do
        reading = create(:reading, challenge: challenge, scheduled_date: local_date)
        post :create, params: { reading_id: reading.id }
        expect(user.user_readings.find_by!(reading: reading).completed_on).to eq(local_date)
        expect(OnScheduleStatistic.new(user, challenge).percentage).to eq(100)
      end
    end
  end

  it 'uses the challenge timezone even when the application timezone differs' do
    challenge.update!(timezone: 'Pacific Time (US & Canada)')
    travel_to(Time.utc(2026, 9, 25, 5)) do
      reading = create(:reading, challenge: challenge, scheduled_date: Date.new(2026, 9, 24))
      post :create, params: { reading_id: reading.id }
      expect(user.user_readings.find_by!(reading: reading).completed_on).to eq(Date.new(2026, 9, 24))
    end
  end

  it 'does not rewrite an earlier check-in when submitted again on its scheduled day' do
    reading = create(:reading, challenge: challenge, scheduled_date: Date.new(2026, 9, 26))
    post :create, params: { reading_id: reading.id }
    original = user.user_readings.find_by!(reading: reading).attributes
    travel_to(Time.utc(2026, 9, 26, 12)) do
      expect { post :create, params: { reading_id: reading.id } }.not_to change(UserReading, :count)
      expect(user.user_readings.find_by!(reading: reading).attributes).to eq(original)
      expect(OnScheduleStatistic.new(user, challenge).percentage).to eq(0)
    end
  end
end
