# frozen_string_literal: true

class StreakFreeze < ApplicationRecord
  belongs_to :user
  belongs_to :challenge

  validates :used_on_date, presence: true
  validates :used_on_date, uniqueness: { scope: [ :user_id, :challenge_id ] }
end
