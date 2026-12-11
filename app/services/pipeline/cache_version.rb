module Pipeline
  # A single "data version" stamped into page cache keys and ETags. Bumping it after a
  # pipeline run makes every cached fragment and page refresh on its next request,
  # and (when Cloudflare credentials are set) purges the CDN by cache tag.
  module CacheVersion
    KEY = "data_version"

    def self.current
      Rails.cache.fetch("#{KEY}/value", expires_in: 5.minutes) { SyncState[KEY]["v"] || 0 }
    end

    def self.bump!(tags: ["boards"])
      v = Time.current.to_i
      SyncState[KEY] = { "v" => v }
      Rails.cache.write("#{KEY}/value", v, expires_in: 5.minutes)
      CdnPurger.purge_tags(tags)
      v
    end
  end
end
