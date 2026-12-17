# /go/ad/:id — counts the click, then sends the visitor to the advertiser. Never cached.
class AdsController < ApplicationController
  BOTS = /bot|crawl|spider|slurp|preview|fetch|curl|wget|python|headless/i

  def click
    ad = Ad.find_by(id: params[:id]) or return redirect_to(root_path, status: :see_other)
    Ad.update_counters(ad.id, clicks: 1) if Ad.live.exists?(ad.id) && !request.user_agent.to_s.match?(BOTS)
    response.headers["Cache-Control"] = "no-store"
    response.headers["X-Robots-Tag"] = "noindex, nofollow"
    redirect_to ad.link_url, allow_other_host: true, status: :found
  end
end
