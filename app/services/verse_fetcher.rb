# frozen_string_literal: true

class VerseFetcher
  GERMAN_VERSIONS = %w[ELB2006 SCHL2000].freeze
  ENGLISH_VERSIONS = %w[ESV NASB ASV KJV NKJV].freeze
  CACHE_TTL = 1.hour

  VerseItem = Struct.new(:verse_number, :verse_text, :version, keyword_init: true)

  def self.fetch(version:, book_number:, chapter_number:)
    fetch_with_version(version: version, book_number: book_number, chapter_number: chapter_number)[:verses]
  end

  def self.fetch_with_version(version:, book_number:, chapter_number:)
    requested_version = version.to_s.upcase.presence || "ESV"

    # If user selected Recovery Version (RCV)
    if requested_version == "RCV"
      verses = RecoveryVersionClient.new.fetch_chapter(book_number: book_number, chapter_number: chapter_number)
      if verses.present?
        return { verses: verses, version: "RCV" }
      end
      # If RCV is unavailable for this chapter/book, fall back to English versions
      requested_version = "ESV"
    end

    cache_key = "verse_fetcher/v1/#{requested_version}/#{book_number}/#{chapter_number}"
    cached = Rails.cache.read(cache_key)
    return cached if cached.present?

    result = load_from_database(requested_version, book_number, chapter_number)
    Rails.cache.write(cache_key, result, expires_in: CACHE_TTL) if result[:verses].present?
    result
  end

  def self.load_from_database(requested_version, book_number, chapter_number)
    is_german = GERMAN_VERSIONS.include?(requested_version)

    fallback_order = if is_german
      [ requested_version ] + (GERMAN_VERSIONS - [ requested_version ])
    else
      [ requested_version ] + (ENGLISH_VERSIONS - [ requested_version ])
    end

    fallback_order.each do |ver|
      verses = Verse.where(version: ver, book_number: book_number, chapter_number: chapter_number).order(:verse_number).to_a
      if verses.present?
        return { verses: serialize_verses(verses), version: ver }
      end
    end

    # Emergency fallback for English requests (e.g. partial test database)
    if !is_german
      verses = Verse.where(version: ENGLISH_VERSIONS, book_number: book_number, chapter_number: chapter_number).order(:verse_number).to_a
      if verses.present?
        first_ver = verses.first.version
        verses = verses.select { |v| v.version == first_ver }
        return { verses: serialize_verses(verses), version: first_ver }
      end
    end

    # If no verses found in the requested language family, return empty
    { verses: [], version: requested_version }
  end
  private_class_method :load_from_database

  def self.serialize_verses(verses)
    verses.map do |v|
      VerseItem.new(verse_number: v.verse_number, verse_text: v.verse_text, version: v.version)
    end
  end
  private_class_method :serialize_verses
end
