module Pipeline
  # A single "data version" stamped into page cache keys and ETags. Bumping it after a
  # pipeline run makes every cached fragment and page refresh on its next request,
  # and (when Cloudflare credentials are set) purges the CDN by cache tag.
  module CacheVersion
    KEY = "data_version"

    # Read on every request, so it is held in process memory for a few seconds;
    # Solid Cache (and then the database) is asked at most that often.
    def self.current
      AppCache.local.fetch("#{KEY}/value", expires_in: 15.seconds) do
        Rails.cache.fetch("#{KEY}/value", expires_in: 5.minutes) { SyncState[KEY]["v"] || 0 }
      end
    end

    def self.bump!(tags: ["boards"])
      v = Time.current.to_i
      SyncState[KEY] = { "v" => v }
      Rails.cache.write("#{KEY}/value", v, expires_in: 5.minutes)
      AppCache.local.delete("#{KEY}/value")
      CdnPurger.purge_tags(tags)
      v
    end
  end
end
