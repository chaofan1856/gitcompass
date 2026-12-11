require "net/http"

# Purges Cloudflare's edge cache by Cache-Tag after data refreshes. A no-op unless
# CLOUDFLARE_ZONE_ID and CLOUDFLARE_API_TOKEN are set (e.g. in local development).
module CdnPurger
  def self.purge_tags(tags)
    zone = ENV["CLOUDFLARE_ZONE_ID"].presence
    token = ENV["CLOUDFLARE_API_TOKEN"].presence
    return false unless zone && token && tags.any?

    uri = URI("https://api.cloudflare.com/client/v4/zones/#{zone}/purge_cache")
    req = Net::HTTP::Post.new(uri, "Authorization" => "Bearer #{token}", "Content-Type" => "application/json")
    req.body = { tags: tags.first(30) }.to_json
    res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 10) { _1.request(req) }
    Rails.logger.info("[cdn] purge #{tags.inspect}: #{res.code}")
    res.is_a?(Net::HTTPSuccess)
  rescue StandardError => e
    Rails.logger.warn("[cdn] purge failed: #{e.class} #{e.message}")
    false
  end
end
