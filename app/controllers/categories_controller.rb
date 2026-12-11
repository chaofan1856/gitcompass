class CategoriesController < ApplicationController
  def index
    cache_page(edge: 1.hour, tags: ["boards"])
    return if performed?
    @roots = Category.cached_roots
  end

  def show
    @category = Category.find_by(slug: params[:slug]) or return not_found
    @sort = params[:sort].presence_in(%w[score week stars]) || "score"
    return not_found if params[:after].present? && !params[:after].to_s.match?(/\A-?\d+(\.\d+)?\.\d+\z/)
    cache_page(edge: 1.hour, tags: ["boards", "cat-#{@category.slug}"], etag: [@category.id, @sort, params[:after]])
    return if performed?

    @parent = @category.parent
    @children = @category.children.where("repos_count > 0")
    scope = Repository.listed.in_categories([@category.id])
    @list = RepoList.new(scope, sort: @sort, after: params[:after])
    @top = scope.order(score: :desc).includes(:translations).limit(5).to_a unless params[:after]
    @rising = RankingEntry.board("week:cat:#{@category.slug}", limit: 5).to_a
    @languages = Rails.cache.fetch(["cat/langs", @category.id, data_version], expires_in: 1.hour) do
      scope.where.not(language: nil).group(:language).order(Arel.sql("count(*) DESC")).limit(6).count
    end
  end
end
