# Embeddable star-history chart: /chart/{owner}/{repo}.svg?theme=dark
class ChartsController < ApplicationController
  def show
    full = "#{params[:owner]}/#{params[:name]}".downcase
    theme = params[:theme].presence_in(StarChartSvg::THEMES.keys) || "light"
    svg = Rails.cache.fetch(["chart", full, theme, data_version], expires_in: 6.hours, skip_nil: true) do
      repo = Repository.find_by("lower(full_name) = ?", full)
      repo && StarChartSvg.new(repo, repo.daily_stats.where(day: 365.days.ago.to_date..).order(:day).pluck(:day, :stars), theme: theme).to_s
    end
    response.headers["Cache-Tag"] = "badges"
    return head(:not_found) unless svg
    expires_in 6.hours, public: true, "s-maxage": 1.day.to_i, stale_while_revalidate: 1.day, stale_if_error: 1.week
    render plain: svg, content_type: "image/svg+xml"
  end
end
