require 'rails_helper'

RSpec.describe UserChallengeEnrollment, type: :model do
  describe 'associations' do
    it { should belong_to(:user) }
    it { should belong_to(:challenge) }
  end

  describe 'validations' do
    # Test uniqueness with a persisted record
    # subject is implicitly created by shoulda-matchers for this test
    subject { FactoryBot.create(:user_challenge_enrollment) }
    it { should validate_uniqueness_of(:user_id).scoped_to(:challenge_id).with_message("already enrolled in this challenge") }
    it { should validate_inclusion_of(:role).in_array(UserChallengeEnrollment::ROLES) }
  end

  describe '#organizer?' do
    it 'returns true when role is organizer' do
      enrollment = FactoryBot.build(:user_challenge_enrollment, :organizer)
      expect(enrollment.organizer?).to be true
    end

    it 'returns false when role is member' do
      enrollment = FactoryBot.build(:user_challenge_enrollment)
      expect(enrollment.organizer?).to be false
    end
  end

  it 'is valid with valid attributes (associated user and challenge)' do
    # FactoryBot.create will ensure associated user and challenge are created and valid
    expect(FactoryBot.create(:user_challenge_enrollment)).to be_valid
  end

  it 'is invalid without a user' do
    enrollment = FactoryBot.build(:user_challenge_enrollment, user: nil)
    expect(enrollment).not_to be_valid
    expect(enrollment.errors[:user]).to include("must exist") # Default error for belongs_to
  end

  it 'is invalid without a challenge' do
    enrollment = FactoryBot.build(:user_challenge_enrollment, challenge: nil)
    expect(enrollment).not_to be_valid
    expect(enrollment.errors[:challenge]).to include("must exist") # Default error for belongs_to
  end

  describe 'initial daily reading email on enrollment' do
    around { |example| Time.use_zone("UTC") { example.run } }

    include ActiveJob::TestHelper

    let(:user) { create(:user, daily_email: true) }
    let(:challenge) { create(:challenge, start_date: Date.current - 1.day, end_date: Date.current + 10.days, timezone: "UTC") }
    let!(:today_reading) { create(:reading, challenge: challenge, scheduled_date: Date.current, book_number: 40, chapter_number: 1) }

    it 'enqueues daily reading email for active challenge with readings today' do
      ActionMailer::Base.deliveries.clear
      expect {
        perform_enqueued_jobs { create(:user_challenge_enrollment, user: user, challenge: challenge) }
      }.to change { ActionMailer::Base.deliveries.count }.by(1)

      expect(EmailLoginToken.where(user: user, reading: today_reading).exists?).to be true
    end

    it 'does not send email if user has daily_email disabled' do
      user_no_email = create(:user, daily_email: false)

      expect {
        create(:user_challenge_enrollment, user: user_no_email, challenge: challenge)
      }.not_to have_enqueued_mail(UserMailer, :daily_reading)
    end

    it 'does not send email if challenge has not started yet' do
      future_challenge = create(:challenge, start_date: Date.current + 5.days, end_date: Date.current + 15.days, timezone: "UTC")

      expect {
        create(:user_challenge_enrollment, user: user, challenge: future_challenge)
      }.not_to have_enqueued_mail(UserMailer, :daily_reading)
    end
  end

  describe '#cleanup_challenge_groups on destroy' do
    let(:challenge) { create(:challenge) }
    let(:user) { create(:user) }
    let!(:enrollment) { create(:user_challenge_enrollment, user: user, challenge: challenge) }
    let(:group) { create(:group, challenge: challenge, creator: user) }
    let(:other_member) { create(:user) }

    before do
      create(:user_group_enrollment, user: user, group: group, created_at: 5.days.ago)
      create(:user_group_enrollment, user: other_member, group: group, created_at: 2.days.ago)
    end

    it 'removes the user from groups in the challenge when they leave the challenge' do
      expect {
        enrollment.destroy
      }.to change { group.users.count }.by(-1)

      expect(group.users).not_to include(user)
      expect(group.users).to include(other_member)
    end

    it 'transfers ownership to the earliest joined member if the leaving user was group creator' do
      enrollment.destroy
      expect(group.reload.creator).to eq(other_member)
    end

    it 'destroys the group if the leaving user was the only member' do
      solo_group = create(:group, challenge: challenge, creator: user)
      create(:user_group_enrollment, user: user, group: solo_group)
      group.destroy # remove the multi-member group for this test

      expect {
        enrollment.destroy
      }.to change(Group, :count).by(-1)
    end

    it 'does not remove the user from groups in other challenges' do
      other_challenge = create(:challenge)
      other_group = create(:group, challenge: other_challenge, creator: user)
      create(:user_challenge_enrollment, user: user, challenge: other_challenge)
      other_group_enrollment = create(:user_group_enrollment, user: user, group: other_group)

      enrollment.destroy

      expect(UserGroupEnrollment.exists?(id: other_group_enrollment.id)).to be true
    end
  end
end
