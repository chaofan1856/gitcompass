class PagesController < ApplicationController
  def ranking
    cache_page(edge: 1.day, browser: 1.hour)
  end

  def about
    cache_page(edge: 1.day, browser: 1.hour)
  end
end
