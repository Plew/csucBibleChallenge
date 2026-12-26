class CampusConnection < ApplicationRecord
  belongs_to :user
  belongs_to :challenge, optional: true
  has_many :sso_identities, dependent: :destroy
  scope :approved, -> { where.not(approved_at: nil) }

  validates :campus_name, :sso_secret, presence: true
  validates :hub_url, presence: true, uniqueness: { case_sensitive: false }
  validate :safe_urls
  before_validation :normalize_hub_url

  def self.https_url(value)
    uri = URI.parse(value.to_s)
    uri if uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.nil? && uri.fragment.nil? && uri.port == 443
  rescue URI::InvalidURIError
    nil
  end

  def self.origin(value)
    uri = https_url(value)
    "https://#{uri.host.downcase}" if uri
  end

  private

  def normalize_hub_url
    self.hub_url = self.class.origin(hub_url) || hub_url
  end

  def safe_urls
    errors.add(:hub_url, "must be an HTTPS origin") unless self.class.origin(hub_url)
    if callback_url.present? && (self.class.origin(callback_url) != hub_url || self.class.https_url(callback_url)&.query.present?)
      errors.add(:callback_url, "must be an exact HTTPS callback on the campus origin, without a query")
    end
  end
end
