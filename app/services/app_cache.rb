# Two cache levels in front of the database:
#   1. LOCAL: memory inside this web process (no I/O at all), kept for a few minutes;
#   2. Rails.cache: Solid Cache, shared by every process and kept across restarts.
# Data keys carry the data version, so a pipeline run or an admin edit still shows
# up at once; the short local life only bounds how stale a value without one can be.
module AppCache
  LOCAL_TTL = 5.minutes

  def self.local
    @local ||= if Rails.application.config.action_controller.perform_caching
      ActiveSupport::Cache::MemoryStore.new(size: Integer(ENV.fetch("LOCAL_CACHE_MB", 64)).megabytes)
    else
      ActiveSupport::Cache::NullStore.new
    end
  end

  def self.fetch(key, expires_in:, local_ttl: LOCAL_TTL, skip_nil: false, &block)
    local.fetch(key, expires_in: [expires_in, local_ttl].min, skip_nil: skip_nil) do
      Rails.cache.fetch(key, expires_in: expires_in, skip_nil: skip_nil, &block)
    end
  end

  def self.read(key)
    local.read(key) || Rails.cache.read(key).tap { local.write(key, _1, expires_in: LOCAL_TTL) if _1 }
  end

  def self.write(key, value, expires_in:)
    local.write(key, value, expires_in: [expires_in, LOCAL_TTL].min)
    Rails.cache.write(key, value, expires_in: expires_in)
  end

  # A counter for this process only (rate budgets); never touches the database.
  def self.bump_counter(key, expires_in:)
    local.increment(key, 1, expires_in: expires_in) || 1
  end
end
