class AddSummaryAttemptedAt < ActiveRecord::Migration[8.1]
  def change
    # Backoff for AI summaries: failures are retried a day later, finished summaries
    # are re-checked against the README a month later.
    add_column :repositories, :summary_attempted_at, :datetime
  end
end
