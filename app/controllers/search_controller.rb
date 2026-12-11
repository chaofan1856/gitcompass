class SearchController < ApplicationController
  def index
    @q = params[:q].to_s.strip.first(100)
    cache_page(edge: 10.minutes, tags: ["boards"], etag: ["search", @q])
    return if performed?
    @results = @q.present? ? RepoSearch.new(@q, locale: I18n.locale).results : []
  end
end
