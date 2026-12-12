module Pipeline
  # Precomputes every leaderboard into ranking_entries (one set per day; rebuilding
  # during the day replaces that day's set). Pages then read one (board, rank) range.
  class RankingBuilder
    LIMIT = 100
    LANGUAGES = 16 # boards for the most common languages
    COLUMNS = { "day" => "stars_1d", "week" => "stars_7d", "month" => "stars_30d" }.freeze

    def run(today: Date.current)
      conn = ActiveRecord::Base.connection
      d = conn.quote(today)
      eligible = <<~SQL.squish
        r.archived = false AND r.hidden = false AND r.anomaly = false AND r.is_fork = false
        AND r.synced_at > now() - interval '3 days'
      SQL
      new_cond = "r.gh_created_at > now() - interval '#{Repository::NEW_DAYS} days'"
      langs = Repository.listed.where.not(language: nil).group("lower(language)").order(Arel.sql("count(*) DESC"))
                        .limit(LANGUAGES).pluck(Arel.sql("lower(language)"))

      Repository.transaction do
        RankingEntry.where(snapshot_on: today).delete_all
        COLUMNS.each do |period, col|
          insert(conn, d, "'#{period}'", col, eligible)
          insert(conn, d, "'#{period}:new'", col, "#{eligible} AND #{new_cond}")
          insert(conn, d, "'#{period}:cat:' || c.slug", col, eligible,
                 join: "JOIN repo_categories rc ON rc.repository_id = r.id JOIN categories c ON c.id = rc.category_id",
                 partition: "c.slug")
          if langs.any?
            insert(conn, d, "'#{period}:lang:' || lower(r.language)", col,
                   "#{eligible} AND lower(r.language) IN (#{langs.map { conn.quote(_1) }.join(',')})",
                   partition: "lower(r.language)")
          end
        end
        # Rank movement versus the previous snapshot of the same board.
        conn.execute(<<~SQL)
          UPDATE ranking_entries cur SET prev_rank = prev.rank
          FROM ranking_entries prev
          WHERE cur.snapshot_on = #{d}
            AND prev.snapshot_on = (SELECT max(snapshot_on) FROM ranking_entries WHERE snapshot_on < #{d})
            AND prev.board = cur.board AND prev.repository_id = cur.repository_id
        SQL
      end
      RankingEntry.where(snapshot_on: ...(today - 400)).delete_all
    end

    private

    def insert(conn, d, board_sql, col, where, join: "", partition: nil)
      over = partition ? "PARTITION BY #{partition} ORDER BY r.#{col} DESC, r.score DESC, r.id" : "ORDER BY r.#{col} DESC, r.score DESC, r.id"
      conn.execute(<<~SQL)
        INSERT INTO ranking_entries (board, snapshot_on, rank, value, repository_id)
        SELECT board, #{d}, rnk, val, id FROM (
          SELECT #{board_sql} AS board, row_number() OVER (#{over}) AS rnk, r.#{col} AS val, r.id
          FROM repositories r #{join}
          WHERE #{where} AND r.#{col} > 0
        ) x WHERE rnk <= #{LIMIT}
      SQL
    end
  end
end
