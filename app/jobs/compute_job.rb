# Rollup → categories → scores → rankings → category stats → alternatives → cache bump.
class ComputeJob < ApplicationJob
  queue_as :pipeline
  limits_concurrency to: 1, key: "compute", duration: 30.minutes

  LOCK_KEY = 0x6763_6f6d # "gcom"

  # Also called inline (perform_now) from SyncJob and BackfillJob, where Solid Queue's
  # concurrency limit does not apply: a session-level advisory lock serialises the runs.
  def perform
    conn = ActiveRecord::Base.connection
    return logger.info("[compute] another run in progress, skipping") unless conn.select_value("SELECT pg_try_advisory_lock(#{LOCK_KEY})")
    begin
      run_steps
    ensure
      conn.execute("SELECT pg_advisory_unlock(#{LOCK_KEY})")
    end
  end

  private

  def run_steps
    Pipeline::GrowthRollup.new.run
    Pipeline::Categorizer.new.run
    Pipeline::Scorer.new.run
    Pipeline::RankingBuilder.new.run
    Pipeline::CategoryStats.new.run
    Pipeline::AlternativesMatcher.new.run
    Pipeline::CacheVersion.bump!
    warm_monthly_charts
  end

  # The monthly chart aggregates a whole month of snapshots: build it here, not on a page view.
  def warm_monthly_charts
    month = Date.current.beginning_of_month
    [month, month.prev_month].each { MonthlyArchive.ranked(_1) }
  rescue ActiveRecord::ActiveRecordError => e
    logger.warn("[compute] monthly chart: #{e.class} #{e.message.first(200)}")
  end
end
