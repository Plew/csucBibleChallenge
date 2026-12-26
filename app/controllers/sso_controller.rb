require "openssl"
require "base64"
require "json"
require "uri"

class SsoController < ApplicationController
  skip_before_action :verify_authenticity_token, only: [ :login ]

  # Inbound SSO: External parent app embeds or redirects with a signed JWT token
  # GET/POST /auth/sso/login
  def login
    token = extract_token

    if token.blank?
      redirect_to new_user_session_path, alert: "SSO token is missing."
      return
    end

    # Look up campus connection to use campus-specific secret if paired
    connection = find_campus_connection_for(token)
    secret = connection ? connection.sso_secret : sso_secret
    if secret.blank? || (provider_hint(token).present? && connection.nil?)
      redirect_to new_user_session_path, alert: "SSO provider is not configured or approved."
      return
    end

    result = decode_jwt(token, secret)

    if result == :expired
      redirect_to new_user_session_path, alert: "SSO token has expired. Please launch again from your parent app."
      return
    elsif result.blank?
      redirect_to new_user_session_path, alert: "Invalid SSO token or signature."
      return
    end

    payload = result
    email = payload["email"].to_s.strip.downcase

    if email.blank?
      redirect_to new_user_session_path, alert: "SSO token must include an email address."
      return
    end

    user = resolve_sso_user(payload, connection)
    unless user
      redirect_to new_user_session_path, alert: "Sign in to your existing account, then launch Campus Hub again to link it."
      return
    end

    # Auto-enroll in challenge if challenge_id or invitation_token is provided, or fallback to paired campus challenge
    challenge_identifier = connection ? connection.challenge_id : (payload["challenge_id"] || payload["invitation_token"])
    enroll_user_in_challenge(user, challenge_identifier) if challenge_identifier.present?

    # Set embedded mode if requested in params or JWT payload
    if params[:embed].present? ? [ "true", "1" ].include?(params[:embed].to_s.downcase) : payload["embed"]
      session[:embedded] = true
    end

    # Log in the user
    log_in user

    # Determine destination URL
    target_path = params[:return_to].presence || payload["return_to"].presence || reading_path
    safe_destination = sanitize_return_to(target_path)

    # Append embed param if in embedded mode and not already present
    if session[:embedded] && !safe_destination.include?("embed=")
      separator = safe_destination.include?("?") ? "&" : "?"
      safe_destination = "#{safe_destination}#{separator}embed=true"
    end

    redirect_to safe_destination, notice: "Signed in successfully via SSO."
  end

  # Outbound SSO: csucBibleChallenge generates a JWT token and redirects back to parent app
  # GET /auth/sso/authorize or GET /auth/sso
  def authorize
    return_to = params[:return_to].to_s
    connection = CampusConnection.approved.find_by(callback_url: return_to)
    unless connection && CampusConnection.https_url(return_to)
      head :bad_request
      return
    end

    if logged_in?
      payload = {
        sub: current_user.id.to_s,
        email: current_user.email,
        name: current_user.username.presence || current_user.email.split("@").first,
        role: current_user.try(:role) || "member",
        iat: Time.current.to_i,
        exp: (Time.current + 5.minutes).to_i,
        aud: connection.hub_url,
        iss: ENV.fetch("SSO_AUDIENCE", "andgodsaid.org")
      }

      secret = connection.sso_secret

      token = encode_jwt(payload, secret)
      separator = return_to.include?("?") ? "&" : "?"
      redirect_to "#{return_to}#{separator}token=#{token}", allow_other_host: true
    else
      session[:sso_return_to] = return_to
      redirect_to new_user_session_path, notice: "Please sign in to connect your account to Campus Hub."
    end
  end

  private

  def sso_secret
    ENV["EXTERNAL_SSO_SECRET"].presence ||
      Rails.application.credentials.dig(:sso, :secret) ||
      Rails.application.credentials.dig(:external_sso_secret)
  end

  def extract_token
    params[:token].presence ||
      params[:jwt].presence ||
      request.headers["Authorization"]&.sub(/^Bearer\s+/i, "")&.strip
  end

  def peek_jwt_payload(token)
    parts = token.to_s.strip.split(".")
    return {} unless parts.length == 3

    payload_raw = Base64.urlsafe_decode64(parts[1]) rescue nil
    return {} unless payload_raw

    parsed = JSON.parse(payload_raw) rescue {}
    parsed.is_a?(Hash) ? parsed : {}
  end

  def provider_hint(token)
    payload = peek_jwt_payload(token)
    payload["campus_url"].presence || payload["hub_url"].presence || payload["iss"].presence
  end

  def find_campus_connection_for(token)
    origin = CampusConnection.origin(provider_hint(token))
    CampusConnection.approved.find_by(hub_url: origin) if origin
  end

  def encode_jwt(payload, secret)
    JWT.encode(payload, secret, "HS256")
  end

  def decode_jwt(token, secret)
    payload, = JWT.decode(token, secret, true, algorithms: [ "HS256" ],
      verify_aud: true, aud: ENV.fetch("SSO_AUDIENCE", "andgodsaid.org"), required_claims: [ "exp", "aud" ])
    return nil unless payload["exp"].is_a?(Numeric) && payload["exp"] <= 1.hour.from_now.to_i + 60
    payload
  rescue JWT::ExpiredSignature
    :expired
  rescue JWT::DecodeError, ArgumentError
    nil
  end

  def resolve_sso_user(payload, connection)
    return find_or_create_sso_user(payload) unless connection
    subject = payload["sub"].to_s
    return nil if subject.blank? || subject.length > 255
    identity = connection.sso_identities.find_by(subject: subject)
    return identity.user if identity

    User.transaction do
      existing = User.find_by("LOWER(email) = ?", payload["email"].to_s.strip.downcase)
      return nil if existing && current_user != existing
      user = existing || find_or_create_sso_user(payload)
      connection.sso_identities.create!(subject: subject, user: user)
      user
    end
  end

  def find_or_create_sso_user(payload)
    email = payload["email"].to_s.strip.downcase
    user = User.find_by("LOWER(email) = ?", email)
    return user if user.present?

    # Auto-provision new user
    display_name = (payload["name"].presence || payload["username"].presence || email.split("@").first).to_s.strip
    base_username = display_name.gsub(/[^a-zA-Z0-9_]/, "_").squeeze("_").sub(/\A_+/, "").sub(/_+\z/, "")
    base_username = "user" if base_username.blank?
    base_username = base_username[0..18]

    candidate_username = base_username
    while User.exists?(username: candidate_username)
      candidate_username = "#{base_username}_#{SecureRandom.hex(2)}"
    end

    User.create!(
      email: email,
      username: candidate_username,
      password: SecureRandom.hex(16),
      version: "ESV",
      daily_email: true,
      daily_email_hour: 6
    )
  end

  def enroll_user_in_challenge(user, identifier)
    challenge = Challenge.find_by(id: identifier) || Challenge.find_by(invitation_token: identifier)
    return unless challenge

    unless user.challenges.include?(challenge)
      user.user_challenge_enrollments.create(challenge: challenge)
    end
    set_active_challenge(challenge)
  end

  def sanitize_return_to(path)
    return reading_path if path.blank?
    # Ensure local path only (no schema, no double slash for protocol-relative URLs)
    if path.start_with?("/") && !path.start_with?("//") && !path.match?(/[\\\r\n]/)
      path
    else
      reading_path
    end
  end
end
