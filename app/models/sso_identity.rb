class SsoIdentity < ApplicationRecord
  belongs_to :campus_connection
  belongs_to :user
  validates :subject, presence: true, length: { maximum: 255 }, uniqueness: { scope: :campus_connection_id }
end
