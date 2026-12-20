require "ipaddr"

# The visitor's real address. Requests reach us through Cloudflare, so the TCP peer
# (and often the last X-Forwarded-For hop) is a Cloudflare edge; Cloudflare puts the
# visitor in CF-Connecting-IP. That header is believed only when the request came
# from a Cloudflare range or through our own proxy, so a visitor cannot pick their
# own address by sending it.
module ClientIp
  # https://www.cloudflare.com/ips/
  CLOUDFLARE_RANGES = %w[
    173.245.48.0/20 103.21.244.0/22 103.22.200.0/22 103.31.4.0/22 141.101.64.0/18
    108.162.192.0/18 190.93.240.0/20 188.114.96.0/20 197.234.240.0/22 198.41.128.0/17
    162.158.0.0/15 104.16.0.0/13 104.24.0.0/14 172.64.0.0/13 131.0.72.0/22
    2400:cb00::/32 2606:4700::/32 2803:f800::/32 2405:b500::/32 2405:8100::/32
    2a06:98c0::/29 2c0f:f248::/32
  ].map { IPAddr.new(_1) }.freeze

  def self.cloudflare?(ip)
    addr = IPAddr.new(ip.to_s)
    CLOUDFLARE_RANGES.any? { _1.include?(addr) }
  rescue IPAddr::Error
    false
  end

  # Our own reverse proxy on the server shows up as a private address; if it does not
  # pass the visitor on in X-Forwarded-For, every visitor would share that address.
  def self.private?(ip)
    addr = IPAddr.new(ip.to_s)
    addr.private? || addr.loopback? || addr.link_local?
  rescue IPAddr::Error
    false
  end

  def self.of(env)
    env["gitcompass.client_ip"] ||= begin
      ip = ActionDispatch::Request.new(env).remote_ip.to_s
      cf = env["HTTP_CF_CONNECTING_IP"].to_s.strip
      cf.present? && (cloudflare?(ip) || private?(ip)) ? cf : ip
    end
  end
end

# Rails' own request.remote_ip (admin sign-in limit, logs) skips Cloudflare hops too.
Rails.application.config.action_dispatch.trusted_proxies =
  ActionDispatch::RemoteIp::TRUSTED_PROXIES + ClientIp::CLOUDFLARE_RANGES

# Anti-scraping and request limits. Only requests that reach this server count:
# pages Cloudflare serves from its cache never get here. Counters live in this
# process's memory, so limiting never adds a database query.
class Rack::Attack
  self.enabled = !Rails.env.test?
  cache.store = ActiveSupport::Cache::MemoryStore.new(size: 32.megabytes)

  SEARCH_BOTS = /Googlebot|Google-InspectionTool|bingbot|Baiduspider|YandexBot|DuckDuckBot|Applebot|Sogou|360Spider|
                 Yeti|NaverBot|Seznam|Qwantbot|GPTBot|OAI-SearchBot|ChatGPT-User|ClaudeBot|Claude-SearchBot|
                 Claude-User|PerplexityBot|facebookexternalhit|Twitterbot|LinkedInBot|Slackbot|TelegramBot|Discordbot/xi
  # Crawlers that bring no visitors, ignore robots.txt or hammer sites.
  # (SEO tools such as AhrefsBot keep to the Crawl-delay in robots.txt and stay allowed.)
  BAD_BOTS = /Bytespider|ImagesiftBot|Barkrowler|AspiegelBot|SeekportBot|ZoominfoBot|MegaIndex|magpie-crawler|
              Scrapy|AwarioBot|Mediatoolkitbot|zgrab|masscan|Nuclei|sqlmap|nikto|WPScan/xi
  # HTTP libraries: fine for a few requests, not for crawling the site.
  SCRIPTS = /python-requests|python-urllib|aiohttp|httpx|Go-http-client|libwww-perl|Java\/|okhttp|node-fetch|
             axios|undici|Wget|curl|HeadlessChrome|PhantomJS|Puppeteer|Playwright|Selenium/xi
  # Probes for software this site does not run. Embeds and repo pages are left out,
  # since a repository may well be called something.php.
  SCANS = %r{/wp-(admin|login|content|includes|json)|xmlrpc\.php|wp-config|phpmyadmin|/\.env|/\.git/|/\.aws|
             /\.ssh|/\.svn|/\.DS_Store|cgi-bin|/vendor/phpunit|eval-stdin|/boaform|/actuator|/solr/|/HNAP1|
             /owa/|/autodiscover|\.(php\d?|aspx?|jsp|cgi|sql|bak|old|swp)\z}xi
  EMBEDS = %r{\A(/[a-z]{2}(-[a-z]{2,4})?)?/(r|badge|chart|compare)/}i

  def self.ip(req) = ClientIp.of(req.env)
  def self.ua(req) = req.user_agent.to_s
  def self.page?(req) = !req.path.start_with?("/assets/", "/go/ad/") && req.path != "/up"

  safelist("health") { |req| req.path == "/up" }

  blocklist("bad bots") { |req| ua(req).match?(BAD_BOTS) }

  # A scanner probe is refused at once; three in ten minutes ban the address for a day.
  blocklist("scanners") do |req|
    Rack::Attack::Fail2Ban.filter("scan:#{ip(req)}", maxretry: 3, findtime: 10.minutes, bantime: 1.day) do
      !req.path.match?(EMBEDS) && req.path.match?(SCANS)
    end
  end

  # An address that keeps getting throttled is shut out for an hour.
  blocklist("repeat offenders") do |req|
    Rack::Attack::Allow2Ban.filter("offender:#{ip(req)}", maxretry: 600, findtime: 10.minutes, bantime: 1.hour) do
      false # counted in the throttled responder below
    end
  end

  # Overall pace per address: one page a second on average, bursts allowed;
  # known search engines and AI assistants get four times as much.
  throttle("pages/ip", limit: ->(req) { ua(req).match?(SEARCH_BOTS) ? 1200 : 300 }, period: 5.minutes) do |req|
    ip(req) if page?(req)
  end
  throttle("burst/ip", limit: ->(req) { ua(req).match?(SEARCH_BOTS) ? 80 : 40 }, period: 10.seconds) do |req|
    ip(req) if page?(req)
  end
  # No user agent at all, or a bare HTTP library: a script, kept slow.
  throttle("scripts/ip", limit: 30, period: 1.minute) do |req|
    ip(req) if page?(req) && (ua(req).blank? || ua(req).match?(SCRIPTS))
  end
  # Search and compare cannot be cached for every query, and may call GitHub.
  throttle("search/ip", limit: 20, period: 1.minute) do |req|
    ip(req) if req.path.match?(%r{\A(/[a-z]{2}(-[a-z]{2,4})?)?/(search|compare)\z}i)
  end
  throttle("admin/ip", limit: 120, period: 1.minute) { |req| ip(req) if req.path.start_with?("/admin") }

  # Fresh hash each time: middleware further out adds headers to it.
  def self.no_store = { "content-type" => "text/plain; charset=utf-8", "cache-control" => "no-store" }

  self.throttled_responder = lambda do |req|
    Rack::Attack::Allow2Ban.filter("offender:#{ip(req)}", maxretry: 600, findtime: 10.minutes, bantime: 1.hour) { true }
    data = req.env["rack.attack.match_data"] || {}
    period = data[:period].to_i.nonzero? || 60
    retry_after = period - (data[:epoch_time].to_i % period)
    [429, no_store.merge("retry-after" => retry_after.to_s), ["Too many requests. Please slow down.\n"]]
  end

  self.blocklisted_responder = ->(_req) { [403, no_store, ["Forbidden\n"]] }
end

ActiveSupport::Notifications.subscribe(/\A(throttle|blocklist)\.rack_attack\z/) do |_name, _start, _finish, _id, payload|
  req = payload[:request]
  next unless req.env["rack.attack.match_type"]
  # One line per address and rule per minute is enough to see what is going on.
  key = "attack-log:#{req.env['rack.attack.matched']}:#{ClientIp.of(req.env)}:#{Time.now.to_i / 60}"
  next unless Rack::Attack.cache.store.write(key, 1, unless_exist: true, expires_in: 2.minutes)
  Rails.logger.warn("[rack-attack] #{req.env['rack.attack.match_type']} #{req.env['rack.attack.matched']} " \
                    "ip=#{ClientIp.of(req.env)} path=#{req.path} ua=#{req.user_agent.to_s[0, 120]}")
end
