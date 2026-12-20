class PagesController < ApplicationController
  def ranking
    cache_page(edge: 1.day, browser: 1.hour)
  end

  def advertise
    cache_page(edge: 1.hour, browser: 10.minutes)
    return if performed?
    @contact = Ad.contact
    @stats = { repos: Repository.listed.count, categories: Category.where(parent_id: nil).count, alternatives: Product.listed.count }
  end

  def about
    cache_page(edge: 1.day, browser: 1.hour)
  end
end
