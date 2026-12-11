module Pipeline
  # Rule-based classification from GitHub topics (strong signal) and words in the
  # name/description (weak signal). Each repository gets one primary category (the
  # best sub-category, or its top-level category) and up to three secondary ones.
  class Categorizer
    TOPIC_WEIGHT = 3
    KEYWORD_WEIGHT = 1
    MIN_SCORE = 1

    def initialize
      @cats = Category.includes(:children).to_a
      @by_id = @cats.index_by(&:id)
    end

    def run(scope = Repository.all)
      scope.find_in_batches(batch_size: 2000) do |batch|
        links = []
        primaries = []
        batch.each do |repo|
          ids, primary = classify(repo)
          primaries << { id: repo.id, primary_category_id: primary }
          ids.each { |cid| links << { repository_id: repo.id, category_id: cid, primary: cid == primary } }
        end
        Repository.transaction do
          RepoCategory.where(repository_id: batch.map(&:id)).delete_all
          RepoCategory.insert_all(links) if links.any?
          BulkUpdate.call(Repository, primaries, types: { primary_category_id: "bigint" })
        end
      end
    end

    # Returns [category ids to link, primary id].
    def classify(repo)
      text = " #{repo.name.tr('-_', '  ')} #{repo.description} ".downcase
      topics = repo.topics.map(&:downcase)
      scored = @cats.filter_map do |c|
        s = (c.topics & topics).size * TOPIC_WEIGHT + c.keywords.count { |k| text.include?(k.downcase) } * KEYWORD_WEIGHT
        [c, s] if s >= MIN_SCORE || (c.topics & topics).any?
      end
      return [[], nil] if scored.empty?

      # Rank roots by their own score plus their best child's score.
      root_scores = Hash.new(0)
      scored.each { |c, s| root_scores[c.parent_id || c.id] += s }
      ranked_roots = root_scores.sort_by { -_2 }.map(&:first)
      best_root = ranked_roots.first
      best_child = scored.select { |c, _| c.parent_id == best_root }.max_by(&:last)&.first
      primary = best_child&.id || best_root

      ids = [best_root, best_child&.id].compact
      ranked_roots.drop(1).first(2).each do |rid|
        ids << rid
        child = scored.select { |c, _| c.parent_id == rid }.max_by(&:last)&.first
        ids << child.id if child
      end
      [ids.uniq.first(5), primary]
    end
  end
end
