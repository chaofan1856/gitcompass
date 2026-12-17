require "net/http"
require "json"

module Github
  # Minimal GitHub client. Works without a token (search API: 10 requests/minute);
  # with GITHUB_TOKEN it gets 30 searches/minute and the GraphQL API.
  class Client
    class Error < StandardError; end
    class NotFound < Error; end
    class RateLimited < Error
      attr_reader :reset_at
      def initialize(reset_at) = (@reset_at = reset_at; super("rate limited until #{reset_at}"))
    end

    API = URI("https://api.github.com")
    MAX_WAIT = 90 # seconds we are willing to sleep for a search rate-limit window
    # Transient failures worth a retry; after that they become Error, which callers rescue.
    NETWORK_ERRORS = [Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout, SocketError, EOFError, IOError,
                      OpenSSL::SSL::SSLError, Errno::ECONNRESET, Errno::ECONNREFUSED, Errno::EHOSTUNREACH,
                      Errno::ENETUNREACH, Errno::ETIMEDOUT, Errno::EPIPE].freeze

    # timeouts: [open, read] seconds; keep them short where a visitor is waiting.
    def initialize(token: ENV["GITHUB_TOKEN"].presence, logger: Rails.logger, timeouts: [10, 30])
      @token = token
      @open_timeout, @read_timeout = timeouts
      @logger = logger
      @last_search_at = nil
    end

    def token? = @token.present?

    # Paces search calls so we stay under the per-minute limit instead of hitting it.
    def search_repositories(query, page: 1, per_page: 100, sort: "stars", order: "desc")
      pace_search!
      get("/search/repositories", q: query, sort: sort, order: order, per_page: per_page, page: page)
    end

    def graphql(query, variables = {})
      raise Error, "GraphQL needs GITHUB_TOKEN" unless token?
      body = request(Net::HTTP::Post, "/graphql", body: { query: query, variables: variables }.to_json)
      if body["errors"].present? && body["data"].nil?
        # GitHub answers an exhausted GraphQL quota with 200 and RATE_LIMITED, not 403.
        raise RateLimited.new(Time.current + 1.hour) if body["errors"].any? { _1["type"] == "RATE_LIMITED" }
        raise Error, body["errors"].map { |e| e["message"] }.join("; ")
      end
      body["data"]
    end

    # README text via raw.githubusercontent.com, which is not counted against API limits.
    # Repository metadata; GitHub follows renames and transfers, so an old name
    # returns the repository under its current name. nil when it does not exist.
    def repository(full_name)
      repository!(full_name)
    rescue Error
      nil
    end

    # Like #repository, but raises NotFound when GitHub has no such repository and
    # Error for anything temporary (rate limit, network), so callers can tell them apart.
    def repository!(full_name)
      # attempt: 4 = no sleeping or retries: this runs inside web requests.
      request(Net::HTTP::Get, "/repos/#{full_name}", attempt: 4)
    end

    def readme(full_name)
      %w[README.md readme.md README.MD Readme.md README.rst README].each do |file|
        uri = URI("https://raw.githubusercontent.com/#{full_name}/HEAD/#{file}")
        res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15) { |h| h.get(uri.request_uri) }
        return res.body.force_encoding("UTF-8").scrub if res.is_a?(Net::HTTPSuccess)
        raise Error, "readme #{full_name}: HTTP #{res.code}" unless res.is_a?(Net::HTTPNotFound)
      end
      nil # the project really has no README
    rescue *NETWORK_ERRORS => e
      raise Error, "readme #{full_name}: #{e.class}"
    end

    private

    def pace_search!
      interval = token? ? 2.1 : 6.2
      if @last_search_at && (elapsed = monotonic - @last_search_at) < interval
        sleep(interval - elapsed)
      end
      @last_search_at = monotonic
    end

    def monotonic = Process.clock_gettime(Process::CLOCK_MONOTONIC)

    def get(path, params) = request(Net::HTTP::Get, "#{path}?#{URI.encode_www_form(params)}")

    def request(klass, path, body: nil, attempt: 1)
      uri = URI.join(API, path)
      req = klass.new(uri)
      req["Accept"] = "application/vnd.github+json"
      req["X-GitHub-Api-Version"] = "2022-11-28"
      req["User-Agent"] = "GitCompass"
      req["Authorization"] = "Bearer #{@token}" if token?
      req["Content-Type"] = "application/json" if body
      req.body = body if body

      res = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: @open_timeout, read_timeout: @read_timeout) { |h| h.request(req) }
      case res.code.to_i
      when 200..299 then JSON.parse(res.body)
      when 301, 302, 307, 308 # renamed or transferred repository
        loc = URI(res["location"].to_s)
        raise Error, "GitHub redirect to #{loc}" unless loc.host == URI(API).host && attempt < 10
        request(klass, loc.request_uri, body: body, attempt: attempt + 1)
      when 403, 429
        rate_limited = res.code == "429" || res["retry-after"].present? || res["x-ratelimit-remaining"] == "0" ||
                       res.body.to_s.include?("rate limit")
        raise Error, "GitHub #{res.code}: #{res.body.to_s[0, 200]}" unless rate_limited
        wait = retry_wait(res)
        raise RateLimited.new(Time.current + wait) if wait > MAX_WAIT || attempt > 3
        @logger.info("[github] rate limited, sleeping #{wait.round}s")
        sleep(wait)
        request(klass, path, body: body, attempt: attempt + 1)
      when 502, 503, 504
        raise Error, "GitHub #{res.code}" if attempt > 3
        sleep(2**attempt)
        request(klass, path, body: body, attempt: attempt + 1)
      when 404, 451 then raise NotFound, "GitHub #{res.code}: #{path}"
      else
        raise Error, "GitHub #{res.code}: #{res.body.to_s[0, 200]}"
      end
    rescue *NETWORK_ERRORS, JSON::ParserError => e
      raise Error, "#{e.class}: #{e.message}" if attempt > 3
      sleep(2**attempt)
      request(klass, path, body: body, attempt: attempt + 1)
    end

    def retry_wait(res)
      return res["retry-after"].to_f if res["retry-after"].present?
      return [res["x-ratelimit-reset"].to_i - Time.now.to_i + 1, 1].max.to_f if res["x-ratelimit-remaining"] == "0"
      60.0
    end
  end
end
