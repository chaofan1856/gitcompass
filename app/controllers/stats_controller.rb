class StatsController < ApplicationController
  def index
    format_from_suffix!
    cache_page(edge: 1.hour, tags: ["boards", "stats"], etag: ["stats", params[:format]])
    return if performed?
    @stats = EcosystemStats.current
    respond_to do |f|
      f.html
      f.md { render formats: :md, content_type: "text/markdown" }
    end
  end
end
