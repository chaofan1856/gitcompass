class CategoriesController < ApplicationController
  def index
    cache_page(edge: 1.hour, tags: ["boards"])
    return if performed?
    @roots = Category.cached_roots
  end

  def show
    slug = params[:slug].to_s
    category_id = Category.slug_ids[slug] or return not_found
    @sort = params[:sort].presence_in(%w[score week stars]) || "score"
    return not_found if params[:after].present? && !params[:after].to_s.match?(/\A-?\d+(\.\d+)?\.\d+\z/)
    base = Repository.listed.in_categories([category_id])
    @languages = AppCache.fetch(["cat/langs", category_id, data_version], expires_in: 1.hour) do
      base.where.not(language: [nil, ""]).group(:language).order(Arel.sql("count(*) DESC")).limit(12).count.to_a
    end
    @lang = @languages.map(&:first).find { _1.casecmp?(params[:lang].to_s) } if params[:lang].present?
    cache_page(edge: 1.hour, tags: ["boards", "cat-#{slug}"], etag: [category_id, @sort, @lang, params[:after]])
    return if performed?
    @category = Category.find(category_id)

    @parent = @category.parent
    # Root: its sub-categories. Sub-category: its siblings, so you can move sideways.
    @nav_parent = @parent || @category
    @nav_children = @nav_parent.children.where("repos_count > 0").order(repos_count: :desc)
    scope = @lang ? base.where(language: @lang) : base
    @list = RepoList.new(scope, sort: @sort, after: params[:after])
    @top = base.order(score: :desc).includes(:translations).limit(5).to_a unless params[:after] || @lang
    @rising = @lang ? [] : RankingEntry.board("week:cat:#{@category.slug}", limit: 5).to_a
  end
end
