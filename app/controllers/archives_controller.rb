# Monthly leaderboards, kept for good: /trending/archive and /trending/2026-12.
class ArchivesController < ApplicationController
  def index
    cache_page(edge: 1.hour, tags: ["boards"], etag: ["archive"])
    return if performed?
    @months = MonthlyArchive.months.filter_map { MonthlyArchive.for(_1) }
  end

  def show
    start = MonthlyArchive.parse(params[:month])
    return not_found unless start && MonthlyArchive.months.include?(start)
    cache_page(edge: 1.hour, tags: ["boards"], etag: ["archive", start])
    return if performed?
    @month = MonthlyArchive.for(start) or return not_found
    months = MonthlyArchive.months
    i = months.index(start)
    @newer = months[i - 1] if i.positive?
    @older = months[i + 1]
    @sparks = MonthlyArchive.sparks(@month.entries.map { _1.repository.id }, start)
  end
end
