module Github
  # Finds repositories through the search API and records today's snapshot for each.
  #
  # The search API returns at most 1,000 results per query, so star ranges are split
  # in half until each range fits. Every page fetched is used (never thrown away).
  class Discovery
    PER_PAGE = 100
    SEARCH_CAP = 1000

    def initialize(client: Client.new, min_stars: nil, new_min_stars: nil, new_days: Repository::NEW_DAYS, logger: Rails.logger)
      @client = client
      @min_stars = (min_stars || ENV.fetch("GITHUB_MIN_STARS", 1000)).to_i
      @new_min_stars = (new_min_stars || ENV.fetch("GITHUB_NEW_MIN_STARS", 100)).to_i
      @new_days = new_days
      @logger = logger
      @seen = 0
    end

    def run
      RepoDailyStat.ensure_partitions!
      sweep(base: "archived:false", lo: @min_stars)
      sweep(base: "archived:false created:>=#{@new_days.days.ago.to_date.iso8601}", lo: @new_min_stars)
      @logger.info("[discovery] upserted #{@seen} repositories")
      @seen
    end

    # Adds or refreshes one repository by name (used by the admin). Returns it, or nil.
    def import(full_name)
      data = @client.repository(full_name) or return nil
      RepoDailyStat.ensure_partitions!
      upsert([data])
      Repository.find_by(github_id: data["id"])
    end

    private

    # Walks the star range [lo, hi] top-down, splitting whenever a range holds more
    # results than the search API can return.
    def sweep(base:, lo:)
      first = search("#{base} stars:>=#{lo}", 1)
      return if first.nil?
      hi = first["items"].first&.dig("stargazers_count") || lo
      walk(base, lo, hi, first)
    end

    def walk(base, lo, hi, first_page = nil)
      query = "#{base} stars:#{lo}..#{hi}"
      page1 = first_page || search(query, 1)
      return if page1.nil?
      total = page1["total_count"].to_i
      if total > SEARCH_CAP && hi > lo
        mid = (lo + hi) / 2
        walk(base, mid + 1, hi)
        walk(base, lo, mid)
        return
      end
      pages = [(total.to_f / PER_PAGE).ceil, SEARCH_CAP / PER_PAGE].min
      (2..pages).each { |p| search(query, p) }
    end

    def search(query, page)
      data = @client.search_repositories(query, page: page, per_page: PER_PAGE)
      upsert(data["items"] || [])
      data
    rescue Client::RateLimited => e
      @logger.warn("[discovery] stopping early: #{e.message}")
      nil
    rescue Client::Error, JSON::ParserError, ActiveRecord::ActiveRecordError => e
      @logger.error("[discovery] skipped #{query} page #{page}: #{e.class}: #{e.message.first(200)}")
      nil
    end

    def upsert(items)
      items = items.uniq { _1["id"] } # a repeated row would make upsert_all fail the whole page
      return if items.empty?
      now = Time.current
      rows = items.map { |it| self.class.attributes_from(it, now) }
      # A repo that was deleted and recreated, or renamed onto another's old name, would
      # collide on the unique lower(full_name) index: free the name from the stale row.
      names = rows.map { _1[:full_name].downcase }
      Repository.where("lower(full_name) IN (?)", names).where.not(github_id: rows.map { _1[:github_id] })
                .update_all(["full_name = full_name || '~stale-' || id, updated_at = ?", now])
      Repository.upsert_all(rows, unique_by: :github_id,
        update_only: %i[full_name owner name description homepage language topics license owner_avatar_url
                        stars forks open_issues archived is_fork gh_created_at gh_pushed_at synced_at])
      ids = Repository.where(github_id: rows.map { _1[:github_id] }).pluck(:github_id, :id).to_h
      today = Date.current
      stats = items.map do |it|
        { repository_id: ids.fetch(it["id"]), day: today, stars: it["stargazers_count"].to_i,
          forks: it["forks_count"].to_i, open_issues: it["open_issues_count"].to_i }
      end
      # Later snapshots of the same day overwrite earlier ones.
      RepoDailyStat.upsert_all(stats, unique_by: %i[repository_id day], update_only: %i[stars forks open_issues])
      hour = now.beginning_of_hour
      RepoHourlySnapshot.upsert_all(stats.map { { repository_id: _1[:repository_id], taken_at: hour, stars: _1[:stars] } },
                                    unique_by: %i[repository_id taken_at], update_only: %i[stars])
      @seen += items.size
    end

    def self.attributes_from(it, now)
      owner = it.dig("owner", "login").to_s
      {
        github_id: it["id"], full_name: it["full_name"], owner: owner, name: it["name"],
        description: it["description"].to_s.strip.first(500).presence, homepage: safe_url(it["homepage"]),
        language: it["language"], topics: Array(it["topics"]).first(20),
        license: normalize_license(it.dig("license", "spdx_id")),
        owner_avatar_url: it.dig("owner", "avatar_url"),
        stars: it["stargazers_count"].to_i, forks: it["forks_count"].to_i, open_issues: it["open_issues_count"].to_i,
        archived: !!it["archived"], is_fork: !!it["fork"],
        gh_created_at: it["created_at"], gh_pushed_at: it["pushed_at"],
        synced_at: now, created_at: now, updated_at: now
      }
    end

    # Only absolute http(s) links: a "javascript:" homepage must never reach an href.
    def self.safe_url(raw)
      url = raw.to_s.strip
      return nil if url.empty? || url.length > 300
      url = "https://#{url}" unless url.match?(%r{\A[a-z][a-z0-9+.-]*:}i)
      uri = URI.parse(url)
      url if %w[http https].include?(uri.scheme&.downcase) && uri.host.present?
    rescue URI::InvalidURIError
      nil
    end

    # GitHub reports "NOASSERTION" when it cannot identify a license.
    def self.normalize_license(spdx)
      spdx.presence unless spdx == "NOASSERTION"
    end
  end
end

