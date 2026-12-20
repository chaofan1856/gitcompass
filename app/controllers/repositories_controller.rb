class RepositoriesController < ApplicationController
  def show
    format_from_suffix!
    asked = "#{params[:owner]}/#{params[:name]}"
    # What the cache check needs (id, exact name, hidden, updated_at) is itself cached,
    # so a page served from the page cache runs no query at all.
    id, full_name, hidden, updated_at = AppCache.fetch(["repo-meta", asked.downcase, data_version], expires_in: 1.hour, skip_nil: true) do
      Repository.where("lower(full_name) = ?", asked.downcase).pick(:id, :full_name, :hidden, :updated_at)
    end
    if id.nil?
      moved = Repository.find_by_name_or_moved(asked)
      id, full_name, hidden, updated_at = moved&.then { [_1.id, _1.full_name, _1.hidden, _1.updated_at] }
    end
    return not_found if id.nil? || hidden
    if full_name != asked
      owner, name = full_name.split("/", 2)
      return redirect_to repo_path(owner: owner, name: name, format: params[:format]), status: :moved_permanently
    end
    cache_page(edge: 1.hour, tags: ["repos", "repo-#{id}"], etag: [id, updated_at, params[:format]])
    return if performed?

    @repo = Repository.includes(:translations, :primary_category, :categories).find(id)

    # Language versions with a description in that language; the others repeat the
    # English text, so they are kept out of the index (noindex, no hreflang).
    @hreflang_locales = ["en"] + @repo.translations.select { _1.tagline.present? }.map(&:locale).intersection(SiteLocales::PREFIXED)
    @untranslated = !@hreflang_locales.include?(I18n.locale.to_s)
    @history = @repo.daily_stats.where(day: 365.days.ago.to_date..).pluck(:day, :stars)
    @similar = @repo.similar.includes(:translations).to_a
    @best_rank = RankingEntry.where(repository_id: @repo.id, board: %w[day week month]).order(:rank, :snapshot_on).first
    respond_to do |f|
      f.html
      f.md { render formats: :md, content_type: "text/markdown" }
    end
  end
end
