# Aggregates for the stats centre. Everything is plain numbers/strings so the whole
# result can sit in Solid Cache until the next pipeline run bumps the data version.
class EcosystemStats
  TREND_DAYS = 30

  def self.current
    Rails.cache.fetch(["eco-stats", Pipeline::CacheVersion.current], expires_in: 2.hours) { new.compute }
  end

  def compute
    base = Repository.listed
    o = base.pick(Arel.sql("count(*)"), Arel.sql("COALESCE(sum(stars),0)"), Arel.sql("COALESCE(sum(stars_7d),0)"),
                  Arel.sql("COALESCE(sum(stars_30d),0)"),
                  Arel.sql("count(*) FILTER (WHERE gh_created_at > now() - interval '#{Repository::NEW_DAYS} days')"),
                  Arel.sql("count(*) FILTER (WHERE gh_pushed_at > now() - interval '90 days')"),
                  Arel.sql("count(*) FILTER (WHERE anomaly)"))
    overview = %i[repos stars stars_7d stars_30d new_repos active anomalies].zip(o.map(&:to_i)).to_h

    trends = CategoryDailyStat.where(day: TREND_DAYS.days.ago.to_date..).order(:day)
                              .pluck(:category_id, :stars_gained).group_by(&:first).transform_values { _1.map(&:last) }
    categories = Category.where(parent_id: nil).order(:position).map do |c|
      { id: c.id, slug: c.slug, icon: c.icon, names: c.names, repos: c.repos_count, stars: c.stars_total.to_i,
        stars_7d: c.stars_7d.to_i, stars_30d: c.stars_30d.to_i, active: c.active_count.to_i,
        growth: c.stars_total.to_i.positive? ? (c.stars_7d.to_f * 100 / c.stars_total).round(2) : 0.0,
        trend: trends[c.id] || [] }
    end.sort_by { -_1[:stars_7d] }

    languages = base.where.not(language: nil).group(:language)
                    .pluck(:language, Arel.sql("count(*)"), Arel.sql("COALESCE(sum(stars_7d),0)"))
                    .map { |l, n, g| { name: l, repos: n, stars_7d: g.to_i } }
    licenses = base.group(:license).order(Arel.sql("count(*) DESC")).limit(10).count.map { |l, n| { name: l, repos: n } }
    years = base.where.not(gh_created_at: nil).group(Arel.sql("extract(year FROM gh_created_at)::int"))
                .order(Arel.sql("1")).count.map { |y, n| { year: y, repos: n } }

    { overview: overview, categories: categories,
      languages_by_repos: languages.sort_by { -_1[:repos] }.first(12),
      languages_by_growth: languages.sort_by { -_1[:stars_7d] }.first(12),
      licenses: licenses, years: years, as_of: (Repository.maximum(:synced_at) || Time.current).utc }
  end
end
