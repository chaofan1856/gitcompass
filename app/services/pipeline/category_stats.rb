module Pipeline
  # Per-category totals for category pages and the stats centre (precomputed).
  class CategoryStats
    def run(today: Date.current)
      conn = ActiveRecord::Base.connection
      conn.execute(<<~SQL)
        WITH agg AS (
          SELECT rc.category_id, count(*) AS n, COALESCE(sum(r.stars), 0) AS stars,
                 COALESCE(sum(r.stars_1d), 0) AS s1, COALESCE(sum(r.stars_7d), 0) AS s7, COALESCE(sum(r.stars_30d), 0) AS s30,
                 count(*) FILTER (WHERE r.gh_pushed_at > now() - interval '90 days') AS active
          FROM repo_categories rc JOIN repositories r ON r.id = rc.repository_id
          WHERE r.archived = false AND r.hidden = false
          GROUP BY rc.category_id
        )
        UPDATE categories c SET repos_count = COALESCE(a.n, 0), stars_total = COALESCE(a.stars, 0),
          stars_7d = COALESCE(a.s7, 0), stars_30d = COALESCE(a.s30, 0), active_count = COALESCE(a.active, 0),
          updated_at = now()
        FROM categories c2 LEFT JOIN agg a ON a.category_id = c2.id
        WHERE c.id = c2.id
      SQL
      conn.execute(<<~SQL)
        INSERT INTO category_daily_stats (category_id, day, repos_count, stars_total, stars_gained)
        SELECT c.id, #{conn.quote(today)}, c.repos_count, c.stars_total,
               COALESCE((SELECT sum(r.stars_1d) FROM repo_categories rc JOIN repositories r ON r.id = rc.repository_id
                         WHERE rc.category_id = c.id AND r.archived = false AND r.hidden = false), 0)
        FROM categories c
        ON CONFLICT (category_id, day) DO UPDATE SET repos_count = EXCLUDED.repos_count,
          stars_total = EXCLUDED.stars_total, stars_gained = EXCLUDED.stars_gained
      SQL
    end
  end
end
