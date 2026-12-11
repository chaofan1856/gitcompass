class RepoDailyStat < ApplicationRecord
  self.primary_key = [:repository_id, :day]
  belongs_to :repository

  # Monthly range partitions. Called before every write so a new month never fails.
  def self.ensure_partitions!(from: Date.current.prev_month, to: Date.current.next_month)
    month = from.beginning_of_month
    while month <= to
      name = "repo_daily_stats_#{month.strftime('%Y_%m')}"
      connection.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS #{name} PARTITION OF repo_daily_stats
        FOR VALUES FROM ('#{month}') TO ('#{month.next_month}')
      SQL
      month = month.next_month
    end
  end
end
