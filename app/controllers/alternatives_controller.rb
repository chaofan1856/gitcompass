class AlternativesController < ApplicationController
  def index
    cache_page(edge: 1.hour, tags: ["boards", "alternatives"])
    return if performed?
    @directory = Product.cached_directory
    @previews = AppCache.fetch(["alternatives/previews", data_version], expires_in: 1.hour) { previews }
  end

  def show
    return not_found unless params[:slug].to_s.match?(/\A[a-z0-9][a-z0-9-]{0,79}\z/)
    product_id = AppCache.fetch(["alt-id", params[:slug].to_s, data_version], expires_in: 1.hour) do
      Product.visible.where(slug: params[:slug].to_s).pick(:id) || 0
    end
    return not_found unless product_id.positive?
    cache_page(edge: 1.hour, tags: ["boards", "alternatives", "alt-#{params[:slug]}"], etag: product_id)
    return if performed?
    @product = Product.find(product_id)
    @group = @product.product_group
    @list = @product.alternatives.includes(:translations).limit(40).to_a
    @curated_ids = @product.product_alternatives.where(source: "curated").pluck(:repository_id).to_set
    @related = @group ? @group.products.where.not(id: @product.id).where("repos_count > 0").limit(12) : []
  end

  private

  # product id => its first three alternatives (for the avatars on the directory).
  def previews
    Product.listed.includes(:product_alternatives).each_with_object({}) do |product, h|
      h[product.id] = product.alternatives.limit(3).pluck(:full_name, :owner_avatar_url)
    end
  end
end
