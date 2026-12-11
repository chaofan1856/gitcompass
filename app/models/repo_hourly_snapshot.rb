class RepoHourlySnapshot < ApplicationRecord
  self.primary_key = [:repository_id, :taken_at]
  belongs_to :repository
  KEEP = 50.hours
end
