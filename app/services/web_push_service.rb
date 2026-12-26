# Provider acceptance is distinct from device display. Never log endpoint URLs or provider bodies.
class WebPushService
  DEFAULT_SUBJECT = "mailto:admin@andgodsaid.org"
  DEFAULT_ICON = "/icons/icon-192x192.png?v=3"
  DEFAULT_BADGE = "/icons/icon-48x48.png?v=3"
  Result = Struct.new(:sent, :expired, :failed, keyword_init: true) do
    def any_sent? = sent > 0
  end

  def self.vapid_config
    config = Rails.application.config.webpush
    { subject: config.vapid_subject.presence || DEFAULT_SUBJECT,
      public_key: config.vapid_public_key, private_key: config.vapid_private_key }
  end

  def self.configured?
    vapid_config.values_at(:public_key, :private_key).all?(&:present?)
  end

  def self.build_payload(title:, body:, path: "/reading", tag: nil)
    path = "/reading" unless path.start_with?("/") && !path.start_with?("//") && !path.match?(/[\\\r\n]/)
    { title: title.to_s.truncate(150), options: { body: body.to_s.truncate(500), icon: DEFAULT_ICON,
      badge: DEFAULT_BADGE, data: { path: path }, tag: tag } }.to_json
  end

  def self.deliver_one(subscription, payload:, ttl: 3600)
    return :invalid unless subscription.valid?
    return :configuration_error unless configured?
    WebPush.payload_send(message: payload, endpoint: subscription.endpoint, p256dh: subscription.p256dh_key,
      auth: subscription.auth_key, vapid: vapid_config, open_timeout: 5, read_timeout: 10, ttl: ttl)
    :sent
  rescue WebPush::ExpiredSubscription, WebPush::InvalidSubscription
    subscription.destroy!
    :expired
  rescue WebPush::Unauthorized, WebPush::ConfigurationError
    :configuration_error
  rescue ArgumentError, URI::InvalidURIError, OpenSSL::PKey::PKeyError
    :invalid
  rescue WebPush::Error, Timeout::Error, SocketError, SystemCallError, OpenSSL::SSL::SSLError, IOError
    :retryable
  end

  # Bounded synchronous helper for device tests/console diagnostics. Scheduled work uses delivery records.
  def self.send_to_subscriptions(subscriptions, **options)
    result = Result.new(sent: 0, expired: 0, failed: 0)
    payload = build_payload(**options)
    subscriptions.find_each do |subscription|
      outcome = deliver_one(subscription, payload: payload)
      Rails.logger.info("web_push subscription_id=#{subscription.id} outcome=#{outcome}")
      case outcome
      when :sent then result.sent += 1
      when :expired then result.expired += 1
      else result.failed += 1
      end
    end
    result
  end

  def self.send_to_user(user, **options)
    send_to_subscriptions(user.push_subscriptions, **options)
  end

  def self.send_to_users(user_ids, **options)
    send_to_subscriptions(PushSubscription.where(user_id: user_ids), **options)
  end
end
