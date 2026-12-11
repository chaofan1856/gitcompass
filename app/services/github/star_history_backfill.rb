module Github
  # Rebuilds the last 30 days of star counts from stargazer timestamps (GraphQL,
  # needs GITHUB_TOKEN), so trending boards are accurate from day one instead of
  # waiting a month for our own snapshots to accumulate.
  class StarHistoryBackfill
    DAYS = 30
    MAX_PAGES = 30 # 3,000 most recent stars per repository

    QUERY = <<~GRAPHQL
      query($owner: String!, $name: String!, $before: String) {
        repository(owner: $owner, name: $name) {
          stargazerCount
          stargazers(last: 100, before: $before) {
            edges { starredAt }
            pageInfo { hasPreviousPage startCursor }
          }
        }
      }
    GRAPHQL

    def initialize(client: Client.new, logger: Rails.logger)
      @client = client
      @logger = logger
    end

    def run(scope: default_scope, limit: 2000)
      return 0 unless @client.token?
      done = 0
      scope.limit(limit).each do |repo|
        backfill(repo)
        done += 1
      rescue Client::RateLimited => e
        @logger.warn("[backfill] stopping: #{e.message}")
        break
      rescue Client::Error => e
        @logger.warn("[backfill] #{repo.full_name}: #{e.message}")
      end
      done
    end

    # Repositories that have no history yet, fastest-growing first.
    def default_scope
      Repository.listed.where(history_days: 0..1).order(Arel.sql("stars_1d DESC, gh_created_at DESC NULLS LAST"))
    end

    def backfill(repo)
      cutoff = DAYS.days.ago
      stamps = []
      before = nil
      total = nil
      MAX_PAGES.times do
        data = @client.graphql(QUERY, owner: repo.owner, name: repo.name, before: before)
        node = data&.dig("repository") or return
        total ||= node["stargazerCount"]
        conn = node["stargazers"]
        stamps.concat(conn["edges"].map { Time.zone.parse(_1["starredAt"]) })
        break if stamps.min && stamps.min < cutoff
        break unless conn.dig("pageInfo", "hasPreviousPage")
        before = conn.dig("pageInfo", "startCursor")
      end
      write(repo, total, stamps, complete_since: stamps.min)
    end

    private

    def write(repo, total, stamps, complete_since:)
      return if total.nil? || stamps.empty?
      now = Time.current
      today = Date.current
      per_day = stamps.group_by(&:to_date).transform_values(&:size)
      first_full_day = [complete_since.to_date + 1, today - DAYS].max
      RepoDailyStat.ensure_partitions!(from: today - DAYS - 1)

      # stars at end of day d = total - stars received after day d
      rows = (first_full_day...today).map do |day|
        after = per_day.sum { |d, n| d > day ? n : 0 }
        { repository_id: repo.id, day: day, stars: total - after }
      end
      RepoDailyStat.insert_all(rows, unique_by: %i[repository_id day]) if rows.any? # real snapshots win

      # Synthetic hourly point 24h ago gives an exact rolling "today" figure.
      last_24h = stamps.count { _1 > now - 24.hours }
      if complete_since <= now - 24.hours
        RepoHourlySnapshot.insert_all([{ repository_id: repo.id, taken_at: (now - 24.hours).beginning_of_hour,
                                         stars: total - last_24h }], unique_by: %i[repository_id taken_at])
      end
    end
  end
end
