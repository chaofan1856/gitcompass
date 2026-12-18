# Monthly leaderboards (/trending/2026-12): the repositories that gained the most stars
# in one calendar month, computed from the daily snapshots. A finished month never
# changes, so it is cached for a long time; the running month follows the data version.
class MonthlyArchive
  LIMIT = 100
  Entry = Struct.new(:repository, :rank, :gained, :prev_rank, keyword_init: true)
  Month = Struct.new(:start, :entries, :covered_from, :as_of, keyword_init: true) do
    def finished? = start.end_of_month < Date.current
    def to_param = start.strftime("%Y-%m")
    def total_gained = entries.sum(&:gained)
  end

  # Months with data, newest first.
  def self.months
    first = Rails.cache.fetch("archive/first-day", expires_in: 12.hours) { RepoDailyStat.minimum(:day) }
    return [] unless first
    m = first.beginning_of_month
    out = []
    while m <= Date.current.beginning_of_month
      out << m
      m = m.next_month
    end
    out.reverse
  end

  def self.parse(param)
    Date.strptime(param.to_s, "%Y-%m")
  rescue Date::Error
    nil
  end

  def self.for(start)
    start = start.beginning_of_month
    rows = ranked(start)
    return nil if rows.empty?
    prev = ranked(start.prev_month).to_h { [_1[:id], _1[:rank]] }
    repos = Repository.includes(:translations).where(id: rows.map { _1[:id] }).index_by(&:id)
    entries = rows.filter_map do |r|
      repo = repos[r[:id]] or next
      Entry.new(repository: repo, rank: r[:rank], gained: r[:gained], prev_rank: prev[r[:id]])
    end
    Month.new(start: start, entries: entries, covered_from: rows.map { _1[:first_day] }.min,
              as_of: rows.map { _1[:last_day] }.max)
  end

  # Daily star counts within the month, for the row sparklines.
  def self.sparks(ids, start)
    return {} if ids.empty?
    RepoDailyStat.where(repository_id: ids, day: start..start.end_of_month)
                 .order(:day).pluck(:repository_id, :stars)
                 .group_by(&:first).transform_values { |rows| rows.map(&:last) }
  end

  # [{id:, rank:, gained:, first_day:, last_day:}], best first. The base is the last
  # snapshot of the previous month, so a month counts from its first day.
  def self.ranked(start)
    finished = start.end_of_month < Date.current
    key = ["archive", start.iso8601, finished ? "final" : Pipeline::CacheVersion.current]
    Rails.cache.fetch(key, expires_in: finished ? 30.days : 1.hour) do
      conn = ActiveRecord::Base.connection
      sql = <<~SQL
        SELECT id, gained, first_day, last_day FROM (
          SELECT s.repository_id AS id,
                 (array_agg(s.stars ORDER BY s.day DESC))[1] - (array_agg(s.stars ORDER BY s.day))[1] AS gained,
                 min(s.day) AS first_day, max(s.day) AS last_day
          FROM repo_daily_stats s
          JOIN repositories r ON r.id = s.repository_id
          WHERE s.day BETWEEN #{conn.quote(start - 1)} AND #{conn.quote(start.end_of_month)}
            AND r.hidden = false AND r.anomaly = false AND r.is_fork = false
          GROUP BY s.repository_id
          HAVING count(*) >= 2
        ) x WHERE gained > 0
        ORDER BY gained DESC, id LIMIT #{LIMIT}
      SQL
      conn.select_rows(sql).each_with_index.map do |(id, gained, first_day, last_day), i|
        { id: id.to_i, rank: i + 1, gained: gained.to_i, first_day: Date.parse(first_day.to_s), last_day: Date.parse(last_day.to_s) }
      end
    end
  end
end
