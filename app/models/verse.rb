require "cgi"

class Verse < ApplicationRecord
  # Verse messages are now associated with readings, not individual verses
  # This allows comments to be version-agnostic

  validates :version, presence: true
  validates :book_number, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 1 } # Assuming book numbers are 1-indexed
  validates :chapter_number, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :verse_number, presence: true, numericality: { only_integer: true, greater_than_or_equal_to: 1 }
  validates :verse_text, presence: true

  def verse_text
    raw = super
    return raw if raw.blank? || !raw.include?("&")

    cleaned = raw.gsub("&ldquo;", '"')
                 .gsub("&rdquo;", '"')
                 .gsub("&lsquo;", "'")
                 .gsub("&rsquo;", "'")
                 .gsub("&mdash;", "—")
                 .gsub("&ndash;", "–")
    CGI.unescapeHTML(cleaned)
  end
end
