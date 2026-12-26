require "base64"
require "openssl"
require "uri"

class PushSubscription < ApplicationRecord
  MAX_DEVICES = 10
  belongs_to :user
  validates :endpoint, presence: true, uniqueness: true, length: { maximum: 2048 }
  validates :p256dh_key, :auth_key, presence: true
  validate :valid_endpoint
  validate :valid_keys

  def valid_endpoint
    uri = URI.parse(endpoint.to_s)
    host = uri.host.to_s.downcase
    allowed = host == "fcm.googleapis.com" ||
      host == "updates.push.services.mozilla.com" ||
      host.match?(/\A[a-z0-9-]+\.push\.services\.mozilla\.com\z/) ||
      host == "web.push.apple.com" ||
      host.match?(/\A[a-z0-9-]+\.push\.apple\.com\z/) ||
      host.match?(/\A[a-z0-9-]+\.notify\.windows\.com\z/)
    unless uri.is_a?(URI::HTTPS) && allowed && uri.port == 443 && uri.userinfo.nil? && uri.fragment.nil?
      errors.add(:endpoint, "must use a supported HTTPS push provider")
    end
  rescue URI::InvalidURIError
    errors.add(:endpoint, "is invalid")
  end

  def valid_keys
    key = decode_key(p256dh_key)
    auth = decode_key(auth_key)
    unless key&.bytesize == 65 && key.getbyte(0) == 4
      errors.add(:p256dh_key, "is invalid")
      return
    end
    point = OpenSSL::PKey::EC::Point.new(OpenSSL::PKey::EC::Group.new("prime256v1"), OpenSSL::BN.new(key, 2))
    errors.add(:p256dh_key, "is invalid") unless point.on_curve?
    errors.add(:auth_key, "is invalid") unless auth&.bytesize == 16
  rescue OpenSSL::OpenSSLError, ArgumentError
    errors.add(:p256dh_key, "is invalid")
  end

  private

  def decode_key(value)
    return unless value.is_a?(String) && value.length <= 128 && value.match?(/\A[A-Za-z0-9_+\/-]+={0,2}\z/)
    Base64.urlsafe_decode64(value.tr("+/", "-_"))
  rescue ArgumentError
    nil
  end
end
