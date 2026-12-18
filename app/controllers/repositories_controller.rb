class RepositoriesController < ApplicationController
  def show
    format_from_suffix!
    @repo = Repository.includes(:translations, :primary_category, :categories)
                      .find_by("lower(full_name) = ?", "#{params[:owner]}/#{params[:name]}".downcase)
    @repo ||= Repository.find_by_name_or_moved("#{params[:owner]}/#{params[:name]}")
    return not_found if @repo.nil? || @repo.hidden?
    if @repo.full_name != "#{params[:owner]}/#{params[:name]}"
      return redirect_to repo_path(owner: @repo.owner, name: @repo.name, format: params[:format]), status: :moved_permanently
    end
    cache_page(edge: 1.hour, tags: ["repos", "repo-#{@repo.id}"], etag: [@repo.id, @repo.updated_at, params[:format]])
    return if performed?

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
