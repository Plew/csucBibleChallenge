class VerseMessage < ApplicationRecord
  belongs_to :reading
  belongs_to :user

  validates :content, presence: true
  validates :verse_number, presence: true, numericality: { only_integer: true, greater_than: 0 }

  # One bounded query for all verse chats, instead of one query per verse.
  def self.for_reading_display(reading_id)
    ranked = where(reading_id: reading_id).select("id, ROW_NUMBER() OVER (PARTITION BY verse_number ORDER BY created_at DESC, id DESC) AS message_rank")
    where("id IN (SELECT id FROM (#{ranked.to_sql}) AS ranked_messages WHERE message_rank <= 50)")
      .includes(user: [ :avatar_attachment, :avatar_blob ])
      .order(:created_at, :id).to_a.group_by(&:verse_number)
  end

  scope :recent, -> { order(created_at: :desc) }
  scope :for_verse, ->(reading_id, verse_number) { where(reading_id: reading_id, verse_number: verse_number) }
end
