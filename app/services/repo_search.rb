# Search over names, descriptions and the localised summaries, using pg_trgm indexes,
# plus category names in every language (so "本地大模型" finds the Local LLM category).
class RepoSearch
  LIMIT = 40

  def initialize(query, locale: I18n.locale)
    @q = query.to_s.strip.first(100)
    @locale = locale.to_s
  end

  def results
    return [] if @q.blank?
    conn = Repository.connection
    q = conn.quote(@q)
    like = conn.quote("%#{Repository.sanitize_sql_like(@q)}%")
    ids_sql = <<~SQL
      SELECT id, max(sim) AS sim FROM (
        SELECT r.id, similarity(r.full_name, #{q}) AS sim FROM repositories r WHERE r.full_name % #{q}
        UNION ALL
        SELECT r.id, 0.9 FROM repositories r WHERE r.full_name ILIKE #{like} OR r.name ILIKE #{like}
        UNION ALL
        SELECT r.id, word_similarity(#{q}, r.description) FROM repositories r WHERE #{q} <% r.description
        UNION ALL
        SELECT r.id, 0.6 FROM repositories r WHERE r.description ILIKE #{like}
        UNION ALL
        SELECT t.repository_id, 0.7 FROM repo_translations t WHERE t.locale = #{conn.quote(@locale)} AND t.tagline ILIKE #{like}
        UNION ALL
        SELECT r.id, 0.8 FROM repositories r WHERE #{conn.quote(@q.downcase.tr(' ', '-'))} = ANY(r.topics)
      ) m GROUP BY id
    SQL
    hits = conn.select_rows("#{ids_sql} ORDER BY sim DESC LIMIT 300").to_h { |id, sim| [id.to_i, sim.to_f] }
    category_ids = matching_categories.flat_map(&:subtree_ids)
    if category_ids.any?
      RepoCategory.where(category_id: category_ids).joins(:repository).merge(Repository.listed)
                  .order("repositories.score DESC").limit(60).pluck(:repository_id)
                  .each { |id| hits[id] = [hits[id].to_f, 0.65].max }
    end
    repos = Repository.listed.where(id: hits.keys).includes(:translations).to_a
    repos.sort_by { |r| -(hits[r.id] * 0.6 + r.score / 100.0 * 0.4) }.first(LIMIT)
  end

  def matching_categories
    needle = @q.downcase
    return [] if needle.length < 2
    Category.all.select do |c|
      c.names.values.any? do |name|
        n = name.downcase
        n.include?(needle) || (needle.length >= 2 && needle.include?(n)) ||
          n.split(/[\s&、與与・·,]+/).any? { |w| w.length >= (w.ascii_only? ? 4 : 2) && needle.include?(w) }
      end
    end.first(3)
  end
end
