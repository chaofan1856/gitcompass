# Hourly: refresh repositories from GitHub, then recompute everything pages read.
class SyncJob < ApplicationJob
  queue_as :pipeline
  limits_concurrency to: 1, key: "sync", duration: 2.hours

  def perform(discover: true)
    Github::Discovery.new.run if discover
    import_missing_alternatives
    ComputeJob.perform_now
  end

  private

  # Curated open-source alternatives not yet in the database: a few per run, so the
  # unauthenticated GitHub quota is never exhausted by this alone.
  def import_missing_alternatives
    discovery = Github::Discovery.new
    Pipeline::AlternativesMatcher.missing_curated(limit: ENV["GITHUB_TOKEN"].present? ? 50 : 8).each do |name|
      discovery.import(name)
    rescue StandardError => e
      logger.warn("[sync] alternative #{name}: #{e.class} #{e.message}")
    end
  end
end
