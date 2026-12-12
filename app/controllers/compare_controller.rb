# Side-by-side comparison of 2–4 projects: /compare?r=owner/a,owner/b
# The list is canonicalised (exact names, sorted, de-duplicated) so each set of
# projects has one URL; anything else 301s to it.
class CompareController < ApplicationController
  MAX = 4

  def index
    names = params[:r].to_s.split(/[,\s]+/).map { normalize(_1) }.compact.uniq(&:downcase).first(MAX)
    found = names.any? ? Repository.where("lower(full_name) IN (?)", names.map(&:downcase)).to_a : []
    missing = names.map(&:downcase) - found.map { _1.full_name.downcase }
    found += missing.filter_map { Repository.find_by_name_or_moved(_1) } # follow GitHub renames
    if params[:add].present? && found.size < MAX && (extra = resolve(params[:add]))
      found << extra
    end
    found = found.uniq(&:id).sort_by { _1.full_name.downcase }
    canonical = found.map(&:full_name).join(",")
    if canonical != params[:r].to_s || params[:add].present?
      return redirect_to(helpers.compare_href(found.map(&:full_name)), status: params[:add].present? ? :see_other : :moved_permanently)
    end
    @repos = Repository.includes(:translations, :primary_category).where(id: found.map(&:id), hidden: false).sort_by { _1.full_name.downcase }

    cache_page(edge: 1.hour, tags: ["repos", *@repos.map { "repo-#{_1.id}" }], etag: ["compare", canonical])
    return if performed?
    ids = @repos.map(&:id)
    @history = RepoDailyStat.where(repository_id: ids, day: 90.days.ago.to_date..).order(:day)
                            .pluck(:repository_id, :day, :stars).group_by(&:first)
                            .transform_values { |rows| rows.map { [_1[1], _1[2]] } }
    @suggestions = suggestions
  end

  private

  # "owner/name", or any GitHub URL to the repo.
  def normalize(raw)
    s = raw.to_s.strip.sub(%r{\Ahttps?://(www\.)?github\.com/}i, "").sub(/\.git\z/, "").split(/[?#]/).first.to_s
    parts = s.split("/").reject(&:empty?)
    return nil unless parts.size >= 2
    name = parts.first(2).join("/")
    name if name.match?(%r{\A[\w.-]{1,100}/[\w.-]{1,100}\z})
  end

  # The "add a project" box takes owner/repo (old names too), a GitHub link, an exact
  # project name ("vue" -> the most-starred repo named vue) or, failing that, a search.
  def resolve(raw)
    q = raw.to_s.strip.first(100)
    if (name = normalize(q))
      return Repository.find_by_name_or_moved(name)
    end
    Repository.listed.where("lower(name) = ?", q.downcase).order(stars: :desc).first ||
      RepoSearch.new(q, locale: I18n.locale).results.max_by(&:stars)
  end

  def suggestions
    base = @repos.first
    return Repository.clean.order(score: :desc).limit(6).to_a if base.nil?
    base.similar(limit: 6).where.not(id: @repos.map(&:id)).to_a
  end
end
