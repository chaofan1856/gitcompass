# Hourly: refresh repositories from GitHub, then recompute everything pages read.
class SyncJob < ApplicationJob
  queue_as :pipeline
  limits_concurrency to: 1, key: "sync", duration: 2.hours

  def perform(discover: true)
    Github::Discovery.new.run if discover
    ComputeJob.perform_now
  end
end
