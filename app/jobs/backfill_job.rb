# Rebuilds 30 days of star history for repositories that have none (needs GITHUB_TOKEN).
class BackfillJob < ApplicationJob
  queue_as :pipeline
  limits_concurrency to: 1, key: "backfill", duration: 3.hours

  def perform(limit: 1500)
    done = Github::StarHistoryBackfill.new.run(limit: limit)
    ComputeJob.perform_now if done.positive?
  end
end
