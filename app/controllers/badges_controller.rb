# frozen_string_literal: true

class BadgesController < ApplicationController
  before_action :require_login
  before_action :set_challenge

  def index
    @badges = BadgeCatalog.all
    @earned_counts = UserBadge
      .where(challenge: @challenge)
      .group(:badge_key)
      .count
    @my_earned = current_user.user_badges
      .where(challenge: @challenge)
      .pluck(:badge_key)
      .to_set
  end

  def show
    @badge = BadgeCatalog.find(params[:badge_key])
    unless @badge
      redirect_to badges_path, alert: I18n.t("badges.not_found")
      return
    end

    @awarded_users = UserBadge
      .where(challenge: @challenge, badge_key: @badge.key)
      .includes(user: [ :avatar_attachment, :avatar_blob ])
      .order(created_at: :asc)
    @is_earned_by_me = current_user.user_badges.exists?(challenge: @challenge, badge_key: @badge.key)
  end

  def equip
    badge = BadgeCatalog.find(params[:badge_key])
    unless badge && current_user.user_badges.exists?(challenge: @challenge, badge_key: badge.key)
      redirect_back fallback_location: badges_path, alert: I18n.t("badges.not_found")
      return
    end

    if current_user.equipped_badge_key == badge.key
      current_user.update!(equipped_badge_key: nil)
      notice_msg = I18n.t("badges.unequipped_notice")
    else
      current_user.update!(equipped_badge_key: badge.key)
      notice_msg = I18n.t("badges.equipped_notice", badge: I18n.t("badges.#{badge.key}.name"))
    end

    if params[:from_account].present?
      redirect_to account_path(badge_panel: 1), notice: notice_msg
    else
      redirect_back fallback_location: badge_path(badge_key: badge.key), notice: notice_msg
    end
  end

  private

  def set_challenge
    @challenge = current_active_challenge
    redirect_to root_path unless @challenge
  end
end
