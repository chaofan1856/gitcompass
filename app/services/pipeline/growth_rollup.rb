module Pipeline
  # Writes stars_1d / stars_7d / stars_30d / forks_7d onto repositories so that
  # list pages read plain indexed columns instead of aggregating time series.
  #
  # Growth = latest stars - stars at the start of the window. When we do not yet hold
  # data reaching back that far, the oldest point we have is used and the covered
  # span is recorded (history_hours / history_days) so pages can say so.
  class GrowthRollup
    def run
      conn = ActiveRecord::Base.connection
      conn.execute(<<~SQL)
        WITH latest AS (
          SELECT DISTINCT ON (repository_id) repository_id, taken_at, stars
          FROM repo_hourly_snapshots ORDER BY repository_id, taken_at DESC
        ), base_1d AS (
          SELECT DISTINCT ON (h.repository_id) h.repository_id, h.taken_at, h.stars
          FROM repo_hourly_snapshots h JOIN latest l USING (repository_id)
          ORDER BY h.repository_id,
                   (h.taken_at <= l.taken_at - interval '23 hours') DESC,  -- prefer a point ≥ 23h old
                   CASE WHEN h.taken_at <= l.taken_at - interval '23 hours' THEN h.taken_at END DESC NULLS LAST,
                   h.taken_at ASC                                           -- otherwise the oldest we have
        )
        UPDATE repositories r SET
          stars_1d = GREATEST(l.stars - b.stars, 0),
          history_hours = LEAST(EXTRACT(EPOCH FROM (l.taken_at - b.taken_at)) / 3600, 24)::int
        FROM latest l JOIN base_1d b USING (repository_id)
        WHERE r.id = l.repository_id
      SQL

      conn.execute(<<~SQL)
        WITH d AS (
          SELECT repository_id, day, stars, forks FROM repo_daily_stats WHERE day >= CURRENT_DATE - 31
        ), latest AS (
          SELECT DISTINCT ON (repository_id) repository_id, day, stars, forks FROM d ORDER BY repository_id, day DESC
        ), w AS (
          SELECT l.repository_id, l.stars, l.forks, l.day AS last_day,
            (SELECT d2.stars FROM d d2 WHERE d2.repository_id = l.repository_id AND d2.day <= l.day - 7  ORDER BY d2.day DESC LIMIT 1) AS s7,
            (SELECT d2.stars FROM d d2 WHERE d2.repository_id = l.repository_id AND d2.day <= l.day - 30 ORDER BY d2.day DESC LIMIT 1) AS s30,
            (SELECT d2.forks FROM d d2 WHERE d2.repository_id = l.repository_id AND d2.day <= l.day - 7 AND d2.forks IS NOT NULL ORDER BY d2.day DESC LIMIT 1) AS f7,
            (SELECT min(d2.day) FROM d d2 WHERE d2.repository_id = l.repository_id) AS first_day,
            (SELECT d2.stars FROM d d2 WHERE d2.repository_id = l.repository_id ORDER BY d2.day ASC LIMIT 1) AS s_first
          FROM latest l
        )
        UPDATE repositories r SET
          stars_7d  = GREATEST(w.stars - COALESCE(w.s7,  w.s_first), 0),
          stars_30d = GREATEST(w.stars - COALESCE(w.s30, w.s_first), 0),
          forks_7d  = CASE WHEN w.f7 IS NULL OR w.forks IS NULL THEN 0 ELSE GREATEST(w.forks - w.f7, 0) END,
          history_days = (w.last_day - w.first_day)
        FROM w WHERE r.id = w.repository_id
      SQL
      # The "today" board can never exceed the weekly figure.
      conn.execute("UPDATE repositories SET stars_7d = stars_1d WHERE stars_1d > stars_7d")
      conn.execute("UPDATE repositories SET stars_30d = stars_7d WHERE stars_7d > stars_30d")
      RepoHourlySnapshot.where(taken_at: ...RepoHourlySnapshot::KEEP.ago).delete_all
    end
  end
end
