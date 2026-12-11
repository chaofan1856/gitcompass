# Keyset ("seek") pagination over an indexed ordering: page 100 costs the same as page 1.
class RepoList
  SORTS = {
    "score" => :score, "stars" => :stars, "week" => :stars_7d, "month" => :stars_30d, "day" => :stars_1d
  }.freeze
  PER_PAGE = 30

  attr_reader :items, :next_cursor

  def initialize(scope, sort: "score", after: nil, per_page: PER_PAGE)
    @col = SORTS.fetch(sort, :score)
    rel = scope.order(@col => :desc, id: :desc).includes(:translations)
    if (cur = decode(after))
      rel = rel.where("(repositories.#{@col}, repositories.id) < (?, ?)", cur[0], cur[1])
    end
    rows = rel.limit(per_page + 1).to_a
    @items = rows.first(per_page)
    last = @items.last
    @next_cursor = rows.size > per_page && last ? "#{last.public_send(@col)}.#{last.id}" : nil
  end

  private

  def decode(token)
    return nil if token.blank?
    a, b = token.to_s.split(".", 2).map { Integer(_1, exception: false) }
    a && b ? [a, b] : nil
  end
end
