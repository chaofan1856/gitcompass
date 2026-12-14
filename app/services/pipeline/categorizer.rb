module Pipeline
  # Rule-based classification into the two-level taxonomy.
  #
  # Signals, strongest first:
  #   - an editor's choice (category_locked repositories are never touched here)
  #   - config/data/category_overrides.yml (hand-picked primary categories)
  #   - the AI summary's pick (ai_category), when Claude has seen the README
  #   - GitHub topics listed on a category
  #   - "strong" phrases ("^word" = the repository name starts with it), then keywords, matched on word boundaries in the name,
  #     description and topics ("word*" matches a prefix; CJK matches as a substring)
  #
  # Each repository gets one primary category (the best sub-category, or its
  # top-level category) plus up to two more top-level categories and their best
  # sub-category.
  class Categorizer
    TOPIC_WEIGHT = 3
    KEYWORD_WEIGHT = 1
    NAME_BONUS = 1
    STRONG_WEIGHT = 8
    AI_WEIGHT = 8
    MAX_TOPIC_HITS = 3
    MAX_KEYWORD_HITS = 4
    MIN_SCORE = 2 # a lone generic keyword is not enough to place a project
    CJK = /\p{Han}|\p{Hiragana}|\p{Katakana}|\p{Hangul}/

    Rule = Struct.new(:cat, :topics, :keywords, :cjk, :strong, :strong_cjk, :name_prefixes, keyword_init: true)

    OVERRIDES = Rails.root.join("config/data/category_overrides.yml")

    def self.overrides
      (YAML.load_file(OVERRIDES) || {}).transform_keys { _1.to_s.downcase }
    end

    VERSION = 2 # bump when the scoring code changes, to re-classify everything

    def initialize(overrides: self.class.overrides)
      @cats = Category.order(:parent_id, :position).to_a
      @by_slug = @cats.index_by(&:slug)
      @by_id = @cats.index_by(&:id)
      @overrides = overrides.filter_map { |name, slug| (c = @by_slug[slug.to_s]) && [name, c] }.to_h
      @root_positions = @cats.reject(&:parent_id).to_h { [_1.id, _1.position] }
      @rules = @cats.map do |c|
        kw_cjk, kw = c.keywords.partition { _1.match?(CJK) }
        prefixes, strong = c.strong_keywords.partition { _1.start_with?("^") }
        st_cjk, st = strong.partition { _1.match?(CJK) }
        Rule.new(cat: c, topics: c.topics.to_set, keywords: self.class.pattern(kw), cjk: kw_cjk,
                 strong: self.class.pattern(st), strong_cjk: st_cjk, name_prefixes: prefixes.map { _1[1..] })
      end
    end

    # One alternation per category; boundaries are "not a letter or digit" so that
    # "rag" does not match "storage" and "orm" does not match "platform".
    def self.pattern(words)
      return nil if words.empty?
      alts = words.sort_by { -_1.size }.map do |w|
        w = w.dup.force_encoding(Encoding::UTF_8)
        w.end_with?("*") ? "#{Regexp.escape(w.chomp('*'))}[\\p{L}\\p{N}]*" : Regexp.escape(w)
      end
      Regexp.new(+"(?<![\\p{L}\\p{N}])(?:#{alts.join('|')})(?![\\p{L}\\p{N}])".encode(Encoding::UTF_8), Regexp::IGNORECASE)
    end

    # "TrafficMonitor" / "my-tv_app" -> "traffic monitor" / "my tv app"
    def self.words_of(name)
      name.to_s.gsub(/([a-z\d])([A-Z])/, '\1 \2').tr("-_.", "   ").downcase
    end

    # Only projects whose inputs changed since their last classification are re-scored:
    # a change to any rule or override changes every fingerprint and re-runs them all.
    def run(scope = Repository.all, force: false)
      scope.where(category_locked: false).find_in_batches(batch_size: 2000) do |batch|
        links = []
        primaries = []
        batch.each do |repo|
          digest = digest_for(repo)
          next if !force && repo.category_digest == digest
          ids, primary = classify(repo)
          primaries << { id: repo.id, primary_category_id: primary, category_digest: digest }
          ids.each { |cid| links << { repository_id: repo.id, category_id: cid, primary: cid == primary } }
        end
        next if primaries.empty?
        Repository.transaction do
          RepoCategory.where(repository_id: primaries.map { _1[:id] }).delete_all
          RepoCategory.insert_all(links) if links.any?
          BulkUpdate.call(Repository, primaries, types: { primary_category_id: "bigint", category_digest: "varchar" })
        end
      end
    end

    def digest_for(repo)
      Digest::MD5.hexdigest([rules_digest, repo.full_name, repo.name, repo.description, repo.topics.join(","), repo.ai_category].join("\u0001"))
    end

    def rules_digest
      @rules_digest ||= Digest::MD5.hexdigest(
        [Pipeline::Categorizer::VERSION,
         @cats.map { [_1.id, _1.slug, _1.parent_id, _1.position, _1.topics, _1.keywords, _1.strong_keywords] },
         @overrides.map { |name, c| [name, c.id] }.sort].to_json
      )
    end

    def scores(repo)
      name = self.class.words_of(repo.name)
      topics = repo.topics.map(&:downcase)
      text = " #{name} #{repo.description} #{topics.join(' ').tr('-', ' ')} ".downcase
      topic_set = topics.to_set
      out = {}
      @rules.each do |r|
        s = [(r.topics & topic_set).size, MAX_TOPIC_HITS].min * TOPIC_WEIGHT
        s += [hits(r.keywords, r.cjk, text), MAX_KEYWORD_HITS].min * KEYWORD_WEIGHT
        s += [hits(r.keywords, r.cjk, name), 2].min * NAME_BONUS
        s += STRONG_WEIGHT if hits(r.strong, r.strong_cjk, text).positive? || r.name_prefixes.any? { name.start_with?(_1) }
        out[r.cat] = s if s.positive?
      end
      if (ai = repo.ai_category.presence && @by_slug[repo.ai_category])
        out[ai] = out.fetch(ai, 0) + AI_WEIGHT
      end
      out
    end

    # Returns [category ids to link, primary id].
    def classify(repo)
      ids, primary = classify_by_rules(repo)
      forced = @overrides[repo.full_name.downcase] or return [ids, primary]
      head = [forced.parent_id, forced.id].compact
      rest = ids.reject { |id| head.include?(id) || @by_id[id]&.parent_id == forced.parent_id && forced.parent_id }
      [(head + rest).uniq.first(5), forced.id]
    end

    def classify_by_rules(repo)
      scored = scores(repo)
      return [[], nil] if scored.empty?

      # A top-level category counts its own score plus its best sub-category's.
      own = Hash.new(0)
      best_child = {}
      scored.each do |c, s|
        if c.parent_id
          best_child[c.parent_id] = [c, s] if s > (best_child[c.parent_id]&.last || 0)
        else
          own[c.id] += s
        end
      end
      roots = (own.keys | best_child.keys).map { |rid| [rid, own[rid] + (best_child[rid]&.last || 0)] }
      ranked = roots.sort_by { |rid, s| [-s, @root_positions.fetch(rid, 999)] }
      top = ranked.first.last
      return [[], nil] if top < MIN_SCORE

      ids = []
      primary = nil
      ranked.first(3).each_with_index do |(rid, total), i|
        break if i.positive? && total < [MIN_SCORE + 1, top / 3].max # weak extras are noise
        child = best_child[rid]&.first
        primary ||= child&.id || rid
        ids << rid
        ids << child.id if child
      end
      [ids.uniq, primary]
    end

    private

    # Distinct matches; a multi-word phrase ("command runner") counts double because
    # it is far more specific than a single word.
    def hits(regex, cjk, text)
      n = regex ? text.scan(regex).map(&:downcase).uniq.sum { _1.include?(" ") ? 2 : 1 } : 0
      n + cjk.sum { text.include?(_1) ? (_1.size >= 3 ? 2 : 1) : 0 }
    end
  end
end
