class TrendingController < ApplicationController
  def index
    @period = params[:period].presence_in(RankingEntry::PERIODS) || "day"
    @new_only = params[:new] == "1"
    category_id = Category.slug_ids[params[:cat].to_s] if params[:cat].present?
    @language = params[:lang].to_s.strip.downcase.presence
    @language = nil unless @language.nil? || language_options.any? { _1.downcase == @language }
    @language = nil if category_id # one filter dimension per board
    cache_page(tags: ["boards"], etag: [@period, @new_only, category_id, @language])
    return if performed?
    @category = Category.find(category_id) if category_id

    board = RankingEntry.board_key(period: @period, new_only: @new_only, category: @category&.slug, language: @language)
    @entries = RankingEntry.board(board, limit: 100).to_a
    @snapshot_on = @entries.first&.snapshot_on
    if @entries.empty?
      @fallback = fallback_scope.order(column => :desc, score: :desc).includes(:translations).limit(50).to_a
      @coverage_hours = Repository.maximum(:history_hours).to_i
      @coverage_days = Repository.maximum(:history_days).to_i
    end
    repos = @entries.any? ? @entries.map(&:repository) : @fallback
    @sparks = Sparklines.for(repos.map(&:id))
    @languages = language_options
    @roots = Category.cached_roots
  end

  # Atom feed per period (global board), for RSS readers and watchers.
  def feed
    @period = params[:period]
    cache_page(edge: 30.minutes, tags: ["boards"], etag: ["feed", @period])
    return if performed?
    @entries = RankingEntry.board(@period, limit: 25).to_a
    render formats: :atom, content_type: "application/atom+xml"
  end

  private

  def column = { "day" => :stars_1d, "week" => :stars_7d, "month" => :stars_30d }.fetch(@period)

  def fallback_scope
    s = Repository.clean
    s = s.created_within(Repository::NEW_DAYS) if @new_only
    s = s.in_categories(@category.subtree_ids) if @category
    s = s.where("lower(language) = ?", @language) if @language
    s
  end

  def language_options
    AppCache.fetch(["trending/langs", data_version], expires_in: 1.hour) do
      Repository.listed.where.not(language: nil).group(:language).order(Arel.sql("count(*) DESC")).limit(16).pluck(:language)
    end
  end
end
