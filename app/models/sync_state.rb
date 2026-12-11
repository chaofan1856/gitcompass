class SyncState < ApplicationRecord
  def self.[](key) = find_by(key: key)&.data || {}

  def self.[]=(key, data)
    upsert({ key: key, data: data, created_at: Time.current, updated_at: Time.current }, unique_by: :key)
  end
end
