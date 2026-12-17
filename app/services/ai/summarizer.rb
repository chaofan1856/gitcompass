require "digest"

module Ai
  # Writes the per-language summary shown on cards and project pages: a one-line
  # tagline, "what it is", "who it is for" and a difficulty, for all ten site
  # languages in a single Claude call with a JSON-schema-constrained answer.
  #
  # Runs only when Anthropic credentials are configured, never during a web request,
  # and only re-runs when the README changed.
  class Summarizer
    MODEL = ENV.fetch("AI_MODEL", "claude-opus-5-5")
    README_CHARS = 12_000

    LOCALE_SCHEMA = {
      type: "object",
      additionalProperties: false,
      required: %w[tagline what audience],
      properties: {
        tagline: { type: "string", description: "One sentence, at most ~20 words (CJK: ~40 characters)." },
        what: { type: "string", description: "2–3 sentences: what the project does and how it is used." },
        audience: { type: "string", description: "One sentence: who should use it." }
      }
    }.freeze

    # The category enum comes from the live taxonomy, so it is built per run.
    def schema
      @schema ||= {
        type: "object",
        additionalProperties: false,
        required: %w[difficulty category locales],
        properties: {
          difficulty: { type: "string", enum: RepoTranslation::DIFFICULTIES },
          category: { type: "string", enum: Category.where.not(parent_id: nil).order(:slug).pluck(:slug),
                      description: "The single best-fitting sub-category slug for what the project mainly is." },
          locales: {
            type: "object",
            additionalProperties: false,
            required: SiteLocales::ALL,
            properties: SiteLocales::ALL.index_with { LOCALE_SCHEMA }
          }
        }
      }
    end

    SYSTEM = <<~TXT.freeze
      You write short, factual descriptions of open-source projects for a project directory read by developers in ten languages.
      Use only what the README and metadata say. Do not invent features, numbers, users or comparisons. If something is unclear, leave it out.
      Keep project names, product names, commands and code identifiers exactly as written (never translate them).
      Write natural, plain text in each language (no Markdown, no emoji, no marketing words such as "revolutionary" or "best").
      difficulty means how hard it is to start using: easy (install and use in minutes), medium (needs setup or domain knowledge), hard (complex infrastructure or expertise).
      category is the directory sub-category that best describes what the project mainly is (not the language it is written in or what it is built with).
    TXT

    def self.available?
      ENV["ANTHROPIC_API_KEY"].present? || ENV["ANTHROPIC_AUTH_TOKEN"].present?
    end

    def initialize(github: Github::Client.new, client: nil, logger: Rails.logger)
      @github = github
      @client = client || Anthropic::Client.new
      @logger = logger
    end

    def run(scope: default_scope, limit: 200)
      count = 0
      scope.limit(limit).each do |repo|
        count += 1 if summarize(repo)
      rescue Anthropic::Errors::RateLimitError => e
        @logger.warn("[ai] rate limited, stopping: #{e.message}")
        break
      rescue Anthropic::Errors::APIStatusError, Anthropic::Errors::APIConnectionError => e
        @logger.warn("[ai] #{repo.full_name}: #{e.class} #{e.message}")
      end
      count
    end

    RETRY_AFTER = 1.day     # after a failed attempt
    RECHECK_AFTER = 30.days # README may have changed since the summary was written

    # Unsummarised projects first (highest score first), then old summaries whose README
    # may have changed. Every attempt is stamped, so a project that keeps failing is
    # retried once a day instead of every hour.
    def default_scope
      has_tr = "EXISTS (SELECT 1 FROM repo_translations t WHERE t.repository_id = repositories.id)"
      Repository.listed
        .where("summary_attempted_at IS NULL OR summary_attempted_at < ?", RETRY_AFTER.ago)
        .where("NOT #{has_tr} OR summary_attempted_at IS NULL OR summary_attempted_at < ?", RECHECK_AFTER.ago)
        .order(Arel.sql("#{has_tr} ASC, score DESC"))
    end

    def summarize(repo)
      repo.update_columns(summary_attempted_at: Time.current)
      readme = @github.readme(repo.full_name).to_s
      digest = Digest::SHA256.hexdigest(readme)[0, 16]
      # Unchanged README and every site language present: nothing to do.
      return false if repo.readme_digest == digest && repo.translations.distinct.count(:locale) >= SiteLocales::ALL.size

      message = @client.beta.messages.create(
        model: MODEL,
        max_tokens: 8000,
        betas: ["server-side-fallback-2026-07-01"],
        fallbacks: :default,
        output_config: { effort: :low, format_: { type: :json_schema, schema: schema } },
        system_: SYSTEM,
        messages: [{ role: "user", content: prompt(repo, readme) }]
      )
      unless message.stop_reason == :end_turn
        @logger.warn("[ai] #{repo.full_name}: stop_reason=#{message.stop_reason}")
        return false
      end
      text = message.content.find { _1.type == :text }&.text
      data = JSON.parse(text.to_s)
      save(repo, data, digest)
      true
    rescue JSON::ParserError => e
      @logger.warn("[ai] #{repo.full_name}: bad JSON #{e.message}")
      false
    rescue Github::Client::Error => e # README temporarily unavailable: try again tomorrow
      @logger.warn("[ai] #{repo.full_name}: #{e.message}")
      false
    end

    private

    def prompt(repo, readme)
      <<~TXT
        Project: #{repo.full_name}
        GitHub description: #{repo.description}
        Primary language: #{repo.language}
        Topics: #{repo.topics.join(', ')}
        Homepage: #{repo.homepage}

        README (may be truncated):
        <readme>
        #{readme[0, README_CHARS]}
        </readme>

        Write the description in these languages: #{SiteLocales::ALL.map { "#{_1} = #{SiteLocales::ENGLISH_NAME[_1]}" }.join('; ')}.
      TXT
    end

    def save(repo, data, digest)
      now = Time.current
      edited = repo.translations.where(reviewed: true).pluck(:locale) # hand-edited text is never overwritten
      rows = SiteLocales::ALL.filter_map do |loc|
        next if edited.include?(loc)
        l = data.dig("locales", loc) or next
        { repository_id: repo.id, locale: loc, tagline: l["tagline"].to_s.strip.first(300),
          what: l["what"].to_s.strip.first(1200), audience: l["audience"].to_s.strip.first(600),
          difficulty: data["difficulty"], reviewed: false, source_digest: digest, created_at: now, updated_at: now }
      end
      RepoTranslation.transaction do
        if rows.any?
          RepoTranslation.upsert_all(rows, unique_by: %i[repository_id locale],
                                     update_only: %i[tagline what audience difficulty source_digest updated_at],
                                     record_timestamps: false)
        end
        cat = data["category"].presence_in(schema.dig(:properties, :category, :enum))
        repo.update_columns(readme_digest: digest, ai_category: cat || repo.ai_category, updated_at: now)
      end
    end
  end
end
