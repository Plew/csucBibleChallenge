class UserChallengeEnrollment < ApplicationRecord
  ROLES = [ "member", "organizer" ].freeze

  belongs_to :user
  belongs_to :challenge

  serialize :awarded_freeze_weeks, coder: JSON
  serialize :awarded_freeze_milestones, coder: JSON

  validates :user_id, uniqueness: { scope: :challenge_id, message: "already enrolled in this challenge" }
  validates :role, inclusion: { in: ROLES }

  before_create :initialize_streak_freezes
  after_create :send_initial_daily_reading_email
  after_destroy :cleanup_challenge_groups

  def organizer?
    role == "organizer"
  end

  def awarded_freeze_weeks_list
    Array(awarded_freeze_weeks).map(&:to_s)
  end

  def awarded_freeze_milestones_list
    Array(awarded_freeze_milestones).map(&:to_i)
  end

  private

  def initialize_streak_freezes
    return unless challenge

    if challenge.streak_freezes_enabled?
      self.streak_freezes_count = [ challenge.initial_streak_freezes.to_i, challenge.max_streak_freezes.to_i ].min
    else
      self.streak_freezes_count = 0
    end
  end

  def cleanup_challenge_groups
    return if challenge.blank? || challenge.destroyed? || challenge.marked_for_destruction?
    return if user.blank? || user.destroyed? || user.marked_for_destruction?

    # 1. Groups this user is enrolled in for this challenge
    UserGroupEnrollment.joins(:group)
                       .where(user_id: user_id, groups: { challenge_id: challenge_id })
                       .find_each do |uge|
      group = uge.group
      if group.creator_id == user_id
        group.transfer_ownership_to_first_joined!(excluding: user)
      end
      uge.destroy
      group.destroy if group.user_group_enrollments.reload.empty?
    end

    # 2. In case user was creator of a group in this challenge but not enrolled in it
    Group.where(challenge_id: challenge_id, creator_id: user_id).find_each do |group|
      group.transfer_ownership_to_first_joined!(excluding: user)
      group.destroy if group.user_group_enrollments.reload.empty?
    end
  end

  def send_initial_daily_reading_email
    return unless user.daily_email?

    today = Time.current.in_time_zone(challenge.timezone).to_date
    return unless challenge.start_date <= today && challenge.end_date >= today

    readings = challenge.readings.where(scheduled_date: today).order(:book_number, :chapter_number).to_a
    return if readings.empty?

    NotificationDelivery.daily_reading(user, challenge, readings)
  end
end
