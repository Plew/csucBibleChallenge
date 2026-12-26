# frozen_string_literal: true

require "rails_helper"

RSpec.describe TopGroupsStatistics do
  let(:challenge) { create(:challenge, timezone: "UTC") }
  let(:today) { Time.current.in_time_zone(challenge.timezone).to_date }
  let(:group) { create(:group, challenge: challenge) }
  let(:user1) { create(:user) }
  let(:user2) { create(:user) }

  before do
    create(:user_group_enrollment, group: group, user: user1)
    create(:user_group_enrollment, group: group, user: user2)
  end

  it "requires all scheduled chapters on a multi-chapter day to count a member as completed today" do
    r1 = create(:reading, challenge: challenge, scheduled_date: today, book_number: 1, chapter_number: 1)
    r2 = create(:reading, challenge: challenge, scheduled_date: today, book_number: 1, chapter_number: 2)

    # user1 completes both chapters; user2 only completes the first chapter
    create(:user_reading, user: user1, reading: r1, completed_on: today)
    create(:user_reading, user: user1, reading: r2, completed_on: today)
    create(:user_reading, user: user2, reading: r1, completed_on: today)

    result = described_class.call(challenge: challenge).first
    expect(result[:today_members_completed]).to eq(1)
    expect(result[:today_total_members]).to eq(2)
    expect(result[:today_check_in_percentage]).to eq(50.0)
  end
end
