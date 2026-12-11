class HomeController < ApplicationController
  def index
    cache_page(tags: ["boards"])
    return if performed?

    @today = RankingEntry.board("day", limit: 6).to_a
    @rising = RankingEntry.board("week:new", limit: 8).to_a
    @fallback = @today.empty?
    if @fallback
      # Until we hold 24h of snapshots, show the strongest new projects by score.
      @today_repos = Repository.clean.created_within(Repository::NEW_DAYS).order(score: :desc).includes(:translations).limit(6)
    end
    @rising_repos = @rising.any? ? @rising.map(&:repository) :
      Repository.clean.created_within(Repository::NEW_DAYS).order(stars: :desc).includes(:translations).offset(6).limit(8)
    @categories = Category.roots.where("repos_count > 0").order(stars_7d: :desc, stars_total: :desc).limit(8)
    @top_rated = Repository.listed.order(score: :desc).includes(:translations).limit(6)
    @stats = Rails.cache.fetch(["home/stats", data_version], expires_in: 1.hour) do
      { repos: Repository.listed.count, updated_at: Repository.maximum(:synced_at),
        new_count: Repository.listed.created_within(Repository::NEW_DAYS).count }
    end
  end
end
