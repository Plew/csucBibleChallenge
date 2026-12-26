class ApplicationController < ActionController::Base
  before_action :set_locale
  before_action :check_badge_notifications
  helper_method :current_user, :logged_in?, :current_active_challenge, :embedded?

  def embedded?
    if params[:embed].present?
      session[:embedded] = [ "true", "1" ].include?(params[:embed].to_s.downcase)
    elsif request.headers["Sec-Fetch-Dest"] == "document"
      session.delete(:embedded)
    end
    !!session[:embedded]
  end

  def current_active_challenge
    return nil unless logged_in?

    if session[:active_challenge_id].present?
      @current_active_challenge ||= current_user.challenges.find_by(id: session[:active_challenge_id])
    end

    @current_active_challenge ||= current_user.active_challenge

    if @current_active_challenge && session[:active_challenge_id] != @current_active_challenge.id
      session[:active_challenge_id] = @current_active_challenge.id
    end

    @current_active_challenge
  end

  def set_active_challenge(challenge_or_id)
    id = challenge_or_id.is_a?(Challenge) ? challenge_or_id.id : challenge_or_id.to_i
    session[:active_challenge_id] = id
    @current_active_challenge = nil
  end

  private

  def set_locale
    I18n.locale = extract_locale || I18n.default_locale
  end

  def extract_locale
    parsed_locale = params[:locale] || cookies[:locale]
    I18n.available_locales.map(&:to_s).include?(parsed_locale) ? parsed_locale : nil
  end

  def current_user
    return @current_user if defined?(@current_user)
    user = User.find_by(id: session[:user_id]) if session[:user_id]
    @current_user = user if user && session[:session_version].to_i == user.session_version
  end

  def authorized_readings
    Reading.where(challenge_id: current_user.user_challenge_enrollments.select(:challenge_id))
  end

  def logged_in?
    !!current_user
  end

  def log_in(user)
    detach_push_device if session[:user_id].present? && session[:user_id] != user.id
    retained = session.to_hash.slice("active_challenge_id", "embedded", "sso_return_to", "user_return_to",
      "pending_reading_id", "pending_reading_date", "group_invitation_token", "challenge_invitation_token", "pending_challenge_id")
    reset_session
    retained.each { |key, value| session[key] = value }
    session[:user_id] = user.id
    session[:session_version] = user.session_version
    @current_user = user
  end

  def detach_push_device
    token = cookies.encrypted[:push_device_token]
    PushSubscription.where(device_token: token).destroy_all if token.present?
  end

  def log_out
    detach_push_device
    reset_session
    @current_user = nil
    @current_active_challenge = nil
  end

  def require_login
    unless logged_in?
      if request.get?
        session[:user_return_to] = request.fullpath
      elsif controller_name == "user_readings" && params[:reading_id].present?
        session[:pending_reading_id] = params[:reading_id].to_i
        session[:pending_reading_date] = params[:date].to_s if params[:date].present?
      end
      redirect_to new_user_session_path, notice: "Please sign in to continue."
    end
  end
  alias_method :authenticate_user!, :require_login

  def check_badge_notifications
    return unless current_user

    cache_key = "badge_notifications/#{current_user.id}"
    badge_keys = Rails.cache.read(cache_key)
    return unless badge_keys.present?

    badge_key = badge_keys.shift
    if badge_keys.empty?
      Rails.cache.delete(cache_key)
    else
      Rails.cache.write(cache_key, badge_keys, expires_in: 1.hour)
    end

    badge = BadgeCatalog.find(badge_key)
    if badge
      flash.now[:badge] = I18n.t("badges.earned_notification", badge: I18n.t("badges.#{badge_key}.name"))
    end
  end
end
