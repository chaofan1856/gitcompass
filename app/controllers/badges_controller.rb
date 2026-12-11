# Embeddable score badge. Third-party READMEs can hotlink this, so it is cached
# for a long time at the edge and never touches the database twice in a day.
class BadgesController < ApplicationController
  def show
    full = "#{params[:owner]}/#{params[:name]}".downcase
    @score = Rails.cache.fetch(["badge", full, data_version], expires_in: 6.hours, skip_nil: true) do
      Repository.where("lower(full_name) = ?", full).pick(:score)
    end
    response.headers["Cache-Tag"] = "badges"
    if @score
      expires_in 6.hours, public: true, "s-maxage": 1.day.to_i, stale_while_revalidate: 1.day, stale_if_error: 1.week
    else # unknown repo: may be discovered within the hour
      expires_in 10.minutes, public: true, "s-maxage": 1.hour.to_i
    end
    render "badges/show", formats: :svg, content_type: "image/svg+xml", layout: false
  end
end
