class ProfileController < ApplicationController
  before_action :require_login

  # GET /profile
  def index
    @user = current_user
    @challenge = current_active_challenge
    if @challenge
      @earned_badges = @user.user_badges.where(challenge: @challenge).order(created_at: :desc)
    else
      @earned_badges = @user.user_badges.order(created_at: :desc)
    end
  end
end
