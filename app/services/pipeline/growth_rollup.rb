module Pipeline
  # Writes stars_1d / stars_7d / stars_30d / forks_7d onto repositories so that
  # list pages read plain indexed columns instead of aggregating time series.
  #
  # Growth = latest stars - stars at the start of the window. When we do not yet hold
  # data reaching back that far, the oldest point we have is used and the covered
  # span is recorded (history_hours / history_days) so pages can say so.
  class GrowthRollup
    # One pass over each series (window + grouped aggregates), so the cost grows linearly
    # with the number of repositories. The earlier version used correlated sub-queries on a
    # CTE, which was quadratic and took over ten minutes at 70k repositories.
    #
    # 1d base: the newest point at least 23 hours older than the latest one, otherwise the oldest.
    HOURLY_WINDOWS = <<~SQL.freeze
      SELECT repository_id, last_at, stars,
             COALESCE(old_at, first_at) AS base_at, COALESCE(old_stars, first_stars) AS base_stars
      FROM (
        SELECT repository_id, last_at,
          (array_agg(stars ORDER BY taken_at DESC))[1] AS stars,
          max(taken_at) FILTER (WHERE taken_at <= last_at - interval '23 hours') AS old_at,
          (array_agg(stars ORDER BY taken_at DESC) FILTER (WHERE taken_at <= last_at - interval '23 hours'))[1] AS old_stars,
          min(taken_at) AS first_at,
          (array_agg(stars ORDER BY taken_at ASC))[1] AS first_stars
        FROM (SELECT repository_id, taken_at, stars, max(taken_at) OVER (PARTITION BY repository_id) AS last_at
              FROM repo_hourly_snapshots) h
        GROUP BY repository_id, last_at
      ) x
    SQL

    # 7d / 30d bases: the newest daily point at least 7 / 30 days before the latest one.
    DAILY_WINDOWS = <<~SQL.freeze
      SELECT repository_id, last_day,
        (array_agg(stars ORDER BY day DESC))[1] AS stars,
        (array_agg(forks ORDER BY day DESC))[1] AS forks,
        (array_agg(stars ORDER BY day DESC) FILTER (WHERE day <= last_day - 7))[1] AS s7,
        (array_agg(stars ORDER BY day DESC) FILTER (WHERE day <= last_day - 30))[1] AS s30,
        (array_agg(forks ORDER BY day DESC) FILTER (WHERE day <= last_day - 7 AND forks IS NOT NULL))[1] AS f7,
        min(day) AS first_day,
        (array_agg(stars ORDER BY day ASC))[1] AS s_first
      FROM (SELECT repository_id, day, stars, forks, max(day) OVER (PARTITION BY repository_id) AS last_day
            FROM repo_daily_stats WHERE day >= CURRENT_DATE - 31) d
      GROUP BY repository_id, last_day
    SQL

    def run
      conn = ActiveRecord::Base.connection
      conn.execute(<<~SQL)
        WITH h AS (#{HOURLY_WINDOWS})
        UPDATE repositories r SET
          stars_1d = GREATEST(h.stars - h.base_stars, 0),
          history_hours = LEAST(EXTRACT(EPOCH FROM (h.last_at - h.base_at)) / 3600, 24)::int
        FROM h WHERE r.id = h.repository_id
      SQL

      conn.execute(<<~SQL)
        WITH w AS (#{DAILY_WINDOWS})
        UPDATE repositories r SET
          stars_7d  = GREATEST(w.stars - COALESCE(w.s7,  w.s_first), 0),
          stars_30d = GREATEST(w.stars - COALESCE(w.s30, w.s_first), 0),
          forks_7d  = CASE WHEN w.f7 IS NULL OR w.forks IS NULL THEN 0 ELSE GREATEST(w.forks - w.f7, 0) END,
          history_days = (w.last_day - w.first_day)
        FROM w WHERE r.id = w.repository_id
      SQL
      # Repositories that discovery no longer refreshes (archived, deleted, under the star
      # threshold) would otherwise keep their last growth figures forever.
      conn.execute(<<~SQL)
        UPDATE repositories SET stars_1d = 0
        WHERE stars_1d <> 0 AND (synced_at IS NULL OR synced_at < now() - interval '2 days')
      SQL
      conn.execute(<<~SQL)
        UPDATE repositories SET stars_7d = 0, stars_30d = 0, forks_7d = 0
        WHERE (stars_7d <> 0 OR stars_30d <> 0 OR forks_7d <> 0) AND (synced_at IS NULL OR synced_at < now() - interval '7 days')
      SQL
      # The "today" board can never exceed the weekly figure.
      conn.execute("UPDATE repositories SET stars_7d = stars_1d WHERE stars_1d > stars_7d")
      conn.execute("UPDATE repositories SET stars_30d = stars_7d WHERE stars_7d > stars_30d")
      RepoHourlySnapshot.where(taken_at: ...RepoHourlySnapshot::KEEP.ago).delete_all
    end
  end
end
