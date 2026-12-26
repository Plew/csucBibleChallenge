# frozen_string_literal: true

require "active_support/cache/file_store"

# FileStore prunes empty hash directories on delete. Another process may already
# have created that directory for an atomic write, whose rename then fails.
class ResilientFileStore < ActiveSupport::Cache::FileStore
  private

  def delete_empty_directories(_directory)
    # Keep the bounded hash directory structure; explicit cache clear still removes it.
  end

  def write_serialized_entry(key, payload, **options)
    super
  rescue Errno::ENOENT
    # A concurrent explicit clear can still remove directories. The computed
    # fetch value is usable; skip this cache write without recomputing the query.
    Rails.logger.warn("cache_write_skipped reason=missing_directory")
    false
  end
end
