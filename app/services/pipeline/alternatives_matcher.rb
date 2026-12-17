module Pipeline
  # Links products to open-source repositories: the curated list first, then repos that
  # call themselves an alternative ("notion-alternative" topic, or "alternative to Notion"
  # in the description). Rebuilt from scratch on every compute; cheap (a few hundred rows).
  class AlternativesMatcher
    # Self-declared matches must also be established projects, and not link lists.
    MIN_AUTO_SCORE = 50
    MIN_AUTO_STARS = 1_000
    MAX_AUTO = 8

    def run
      products = Product.visible.to_a
      return 0 if products.empty?
      by_name = Repository.where("lower(full_name) IN (?)", products.flat_map(&:curated).map(&:downcase).uniq)
                          .pluck(:full_name, :id).to_h { [_1.downcase, _2] }
      rows = []
      products.each do |product|
        taken = {}
        product.curated.each_with_index do |name, i|
          id = by_name[name.downcase] or next
          next if taken[id]
          taken[id] = true
          rows << { product_id: product.id, repository_id: id, source: "curated", position: i }
        end
        excluded = product.excluded.map(&:downcase)
        auto_ids(product).each do |id, full_name|
          next if taken[id] || excluded.include?(full_name.downcase)
          taken[id] = true
          rows << { product_id: product.id, repository_id: id, source: "auto", position: 1000 }
        end
      end
      ProductAlternative.transaction do
        ProductAlternative.delete_all
        ProductAlternative.insert_all(rows) if rows.any?
        refresh_counts
      end
      rows.size
    end

    # Repositories still missing from the database (renamed or never discovered).
    def self.missing_curated(limit: nil)
      names = Product.visible.pluck(:curated).flatten.uniq
      have = Repository.where("lower(full_name) IN (?)", names.map(&:downcase)).pluck(:full_name).map(&:downcase)
      missing = names.reject { have.include?(_1.downcase) }
      # Rotate by hour, so names that keep failing (gone from GitHub) cannot hold every slot.
      missing = missing.rotate((Time.current.to_i / 3600) * limit) if limit && missing.size > limit
      limit ? missing.first(limit) : missing
    end

    private

    def auto_ids(product)
      names = ([product.name] + product.aliases).map(&:strip).reject(&:empty?).uniq
      slugs = ([product.slug] + names.map { _1.parameterize }).uniq
      topics = slugs.map { "#{_1}-alternative" }
      pattern = "alternatives? (to|for) (#{names.map { Regexp.escape(_1).gsub("'", "''") }.join('|')})([^[:alnum:]]|$)"
      Repository.listed.where("score >= ? AND stars >= ?", MIN_AUTO_SCORE, MIN_AUTO_STARS)
                .where.not("name ILIKE 'awesome%' OR 'awesome' = ANY(topics) OR 'awesome-list' = ANY(topics)")
                .where("topics && ARRAY[?]::varchar[] OR description ~* ?", topics, pattern)
                .order(score: :desc).limit(MAX_AUTO).pluck(:id, :full_name)
    end

    def refresh_counts
      ActiveRecord::Base.connection.execute(<<~SQL)
        UPDATE products p SET repos_count = COALESCE(s.n, 0), stars_total = COALESCE(s.stars, 0)
        FROM products p2
        LEFT JOIN (
          SELECT pa.product_id, count(*) AS n, sum(r.stars) AS stars
          FROM product_alternatives pa JOIN repositories r ON r.id = pa.repository_id
          WHERE r.archived = false AND r.hidden = false
          GROUP BY pa.product_id
        ) s ON s.product_id = p2.id
        WHERE p.id = p2.id
      SQL
    end
  end
end
