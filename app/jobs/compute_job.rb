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
  end
end
