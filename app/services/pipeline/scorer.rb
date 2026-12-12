module Pipeline
  # Quality score 0–100, published on /about/ranking. Weights:
  #   momentum 25 · maintenance 25 · community 20 · docs 15 · reliability 15
  class Scorer
    WEIGHTS = { momentum: 0.25, maintenance: 0.25, community: 0.20, docs: 0.15, reliability: 0.15 }.freeze
    OSI_COMMON = %w[MIT Apache-2.0 BSD-3-Clause BSD-2-Clause GPL-3.0 GPL-2.0 LGPL-3.0 LGPL-2.1 MPL-2.0 AGPL-3.0 ISC
                    Unlicense 0BSD EPL-2.0 Zlib BSL-1.0 CC0-1.0 Artistic-2.0 OFL-1.1 EUPL-1.2 MIT-0 WTFPL].freeze

    TYPES = { score: "int", score_momentum: "int", score_maintenance: "int", score_community: "int",
              score_docs: "int", score_reliability: "int", anomaly: "boolean", anomaly_reason: "varchar",
              beginner_friendly: "boolean" }.freeze

    def run
      Repository.find_in_batches(batch_size: 2000) do |batch|
        now = Time.current
        rows = batch.map do |r|
          parts = self.class.components(r, now)
          total = WEIGHTS.sum { |k, w| parts[k] * w }.round
          anomaly, reason = r.anomaly_override.nil? ? self.class.anomaly(r) : [r.anomaly_override, ("manual" if r.anomaly_override)]
          total = [total, 45].min if anomaly
          { id: r.id, score: total, score_momentum: parts[:momentum], score_maintenance: parts[:maintenance],
            score_community: parts[:community], score_docs: parts[:docs], score_reliability: parts[:reliability],
            anomaly: anomaly, anomaly_reason: reason, beginner_friendly: self.class.beginner_friendly?(r) }
        end
        BulkUpdate.call(Repository, rows, types: TYPES)
      end
    end

    def self.components(r, now)
      { momentum: momentum(r, now), maintenance: maintenance(r, now), community: community(r),
        docs: docs(r), reliability: reliability(r, now) }
    end

    # Growth relative to size plus absolute growth, so both small fast risers and
    # large steadily-growing projects score well. New repos without history use
    # their average daily stars since creation.
    def self.momentum(r, now)
      weekly = r.stars_7d.to_f
      if r.history_days < 2 && r.gh_created_at
        age_days = [(now - r.gh_created_at) / 1.day, 1].max
        weekly = [weekly, r.stars / age_days * 7].max if age_days <= Repository::NEW_DAYS
      end
      return 0 if weekly <= 0
      relative = (weekly / [r.stars, 1].max) * 100 # % growth per week
      abs = Math.log10(weekly + 1) / Math.log10(20_000) * 100
      rel = Math.log10(relative + 1) / Math.log10(51) * 100
      clamp(abs * 0.6 + rel * 0.4)
    end

    def self.maintenance(r, now)
      return 0 if r.archived
      days = r.gh_pushed_at ? (now - r.gh_pushed_at) / 1.day : 9999
      case days
      when ..7 then 100
      when ..30 then 88
      when ..90 then 70
      when ..180 then 50
      when ..365 then 30
      else 8
      end
    end

    def self.community(r)
      stars = Math.log10(r.stars + 1) / Math.log10(200_000) * 100
      forks = Math.log10(r.forks + 1) / Math.log10(30_000) * 100
      clamp(stars * 0.6 + forks * 0.4)
    end

    def self.docs(r)
      pts = 0
      pts += 30 if r.description.present? && r.description.length >= 20
      pts += 25 if r.homepage.present?
      pts += [r.topics.size * 5, 25].min
      pts += 20 if r.license.present?
      clamp(pts)
    end

    def self.reliability(r, now)
      return 0 if r.archived
      pts = 0
      pts += r.license.present? ? (OSI_COMMON.include?(r.license) ? 40 : 25) : 0
      age = r.gh_created_at ? (now - r.gh_created_at) / 1.day : 0
      pts += age > 730 ? 30 : age > 365 ? 24 : age > 180 ? 16 : 8
      ratio = r.open_issues.to_f / [r.stars, 1].max
      pts += ratio < 0.02 ? 30 : ratio < 0.05 ? 22 : ratio < 0.1 ? 12 : 4
      clamp(pts)
    end

    # Star bursts with no matching fork growth are the typical signature of bought stars.
    def self.anomaly(r)
      return [false, nil] if r.history_days < 7
      if r.stars_7d >= 1500 && r.forks_7d * 200 < r.stars_7d
        [true, "stars_without_forks"]
      else
        [false, nil]
      end
    end

    def self.beginner_friendly?(r)
      (r.topics & %w[beginner-friendly good-first-issue good-first-issues hacktoberfest first-timers-only beginners]).any?
    end

    def self.clamp(v) = v.to_f.clamp(0, 100).round
  end
end
