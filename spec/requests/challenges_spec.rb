require 'rails_helper'

RSpec.describe "Challenges", type: :request do
  describe "GET /challenges" do
    let!(:visible_challenge) { create(:challenge, title: "Visible Challenge", hidden: false, start_date: Date.current, end_date: Date.current + 30.days) }
    let!(:hidden_challenge) { create(:challenge, title: "Hidden Challenge", hidden: true, start_date: Date.current, end_date: Date.current + 30.days) }
    let!(:past_challenge) { create(:challenge, title: "Past Challenge", hidden: false, start_date: Date.current - 60.days, end_date: Date.current - 30.days) }

    it "returns http success" do
      get challenges_path
      expect(response).to have_http_status(:success)
    end

    it "displays only visible and active challenges" do
      get challenges_path
      expect(response.body).to include("Visible Challenge")
      expect(response.body).not_to include("Hidden Challenge")
      expect(response.body).not_to include("Past Challenge")
    end

    it "does not display hidden challenges even if they are active" do
      get challenges_path
      expect(response.body).not_to include("Hidden Challenge")
    end
  end

  describe "GET /challenges/:id" do
    let(:challenge) { create(:challenge) }

    it "returns http success" do
      get challenge_path(challenge)
      expect(response).to have_http_status(:success)
    end

    it "displays challenge details" do
      get challenge_path(challenge)
      expect(response.body).to include(challenge.title)
    end

    it "allows accessing hidden challenges directly by ID" do
      hidden_challenge = create(:challenge, title: "Hidden Challenge", hidden: true)
      get challenge_path(hidden_challenge)
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Hidden Challenge")
    end
  end

  describe "GET /challenges/new" do
    let(:user) { create(:user, can_create_challenges: true) }

    before do
      post user_session_path, params: { session: { email: user.email, password: "password123" } }
    end

    it "renders both Old Testament and New Testament book options" do
      get new_challenge_path
      expect(response).to have_http_status(:success)
      expect(response.body).to include("Old Testament")
      expect(response.body).to include("New Testament")
      expect(response.body).to include("Genesis")
      expect(response.body).to include("Psalms")
      expect(response.body).to include("Matthew")
    end

    it "offers streak freezes unchecked by default" do
      get new_challenge_path
      toggle = Nokogiri::HTML(response.body).at_css('input[type="checkbox"][name="challenge[streak_freezes_enabled]"]')
      expect(toggle).to be_present
      expect(toggle["checked"]).to be_nil
    end
  end

  describe "POST /challenges with Old Testament books" do
    let(:user) { create(:user, can_create_challenges: true) }

    before do
      post user_session_path, params: { session: { email: user.email, password: "password123" } }
    end

    [ nil, "0", "1" ].each do |freeze_setting|
      it "#{freeze_setting == '1' ? 'enables' : 'disables'} freezes when the creation setting is #{freeze_setting.inspect}" do
        attributes = { name: "Freeze choice", start_date: Date.current.to_s, timezone: "UTC" }
        attributes[:streak_freezes_enabled] = freeze_setting unless freeze_setting.nil?

        expect {
          post challenges_path, params: { challenge: attributes, selected_books: [ "57" ] }
        }.to change(Challenge, :count).by(1)

        challenge = Challenge.order(:id).last
        expect(challenge.streak_freezes_enabled?).to eq(freeze_setting == "1")
        expected_freezes = freeze_setting == "1" ? challenge.initial_streak_freezes : 0
        expect(challenge.user_challenge_enrollments.find_by!(user: user).streak_freezes_count).to eq(expected_freezes)
      end
    end

    it "creates readings for selected Old Testament books" do
      expect {
        post challenges_path, params: {
          challenge: {
            name: "Genesis Challenge",
            description: "Read Genesis",
            start_date: Date.current.to_s,
            timezone: "Eastern Time (US & Canada)",
            chapters_per_day: 1
          },
          selected_books: [ "1" ] # Genesis (book 1, 50 chapters)
        }
      }.to change(Challenge, :count).by(1)

      challenge = Challenge.last
      expect(challenge.readings.count).to eq(50)
      expect(challenge.readings.first.book_number).to eq(1)
      expect(challenge.readings.first.chapter_number).to eq(1)
      expect(challenge.readings.last.chapter_number).to eq(50)
    end

    it "creates a visible challenge when hidden is false" do
      post challenges_path, params: {
        challenge: {
          name: "Visible Public Challenge",
          start_date: Date.current.to_s,
          timezone: "UTC",
          chapters_per_day: 1,
          hidden: "0"
        },
        selected_books: [ "57" ] # Philemon (1 chapter)
      }

      challenge = Challenge.find_by(name: "Visible Public Challenge")
      expect(challenge).to be_present
      expect(challenge.hidden).to be(false)
    end

    it "creates a hidden challenge when hidden is true" do
      post challenges_path, params: {
        challenge: {
          name: "Private Hidden Challenge",
          start_date: Date.current.to_s,
          timezone: "UTC",
          chapters_per_day: 1,
          hidden: "1"
        },
        selected_books: [ "57" ]
      }

      challenge = Challenge.find_by(name: "Private Hidden Challenge")
      expect(challenge).to be_present
      expect(challenge.hidden).to be(true)
    end
  end
end
