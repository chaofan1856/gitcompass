# A commercial product with open-source alternatives (/alternatives/:slug).
class Product < ApplicationRecord
  belongs_to :product_group, optional: true
  has_many :product_alternatives, -> { order(:position) }, dependent: :delete_all
  has_many :repositories, through: :product_alternatives

  scope :visible, -> { where(hidden: false) }
  scope :listed, -> { visible.where("repos_count > 0") }

  def to_param = slug

  # Listed open-source alternatives, curated ones first, then by score.
  def alternatives
    Repository.listed.joins(:product_alternatives).where(product_alternatives: { product_id: id })
      .order(Arel.sql("product_alternatives.source = 'curated' DESC, product_alternatives.position, repositories.score DESC"))
  end

  # "notion", "Notion alternative", "notion 替代" ... => the Notion product.
  def self.match(query)
    q = query.to_s.downcase.gsub(/open[- ]?source|alternatives?|替代品?|开源|開源|代替|대안|alternativ\w*|альтернатив\w*|free|免费|免費/, " ").squish
    return nil if q.length < 2
    listed.find { |p| ([p.name, p.slug] + p.aliases).any? { _1.downcase == q } }
  end

  def self.cached_directory
    Rails.cache.fetch(["alternatives/dir", maximum(:updated_at), ProductGroup.maximum(:updated_at)], expires_in: 1.hour) do
      ProductGroup.order(:position).includes(:products).to_a.map { |g| [g, g.products.select { _1.repos_count.positive? }] }.reject { _2.empty? }
    end
  end
end
