# Hourly: refresh repositories from GitHub, then recompute everything pages read.
class SyncJob < ApplicationJob
  queue_as :pipeline
  # A run slowed by rate-limit sleeps can take over an hour; the lock must outlast it,
  # or a second discovery would start on the same search quota.
  limits_concurrency to: 1, key: "sync", duration: 6.hours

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
      repo = discovery.import(name)
      # GitHub redirects renamed repositories: follow the new name in the curated lists.
      if repo && repo.full_name.casecmp?(name) == false
        Product.where("? = ANY(curated)", name).update_all(["curated = array_replace(curated, ?, ?)", name, repo.full_name])
        logger.info("[sync] alternative #{name} is now #{repo.full_name}")
      end
    rescue StandardError => e
      logger.warn("[sync] alternative #{name}: #{e.class} #{e.message}")
    end
  end
end
