module Admin
  # Open-source alternatives directory: products (commercial software), their curated
  # alternatives and exclusions. Saving rebuilds the links at once (takes well under a second).
  class ProductsController < BaseController
    before_action :set_product, only: %i[edit update destroy]

    def index
      @groups = ProductGroup.order(:position).to_a
      @products = Product.order(:position).group_by(&:product_group_id)
      @missing = Pipeline::AlternativesMatcher.missing_curated
    end

    def new
      @product = Product.new(product_group_id: params[:group_id], position: (Product.maximum(:position) || 0) + 1)
    end

    def create
      @product = Product.new
      save_product(:new)
    end

    def edit
      @links = @product.product_alternatives.includes(:repository).order(:source, :position).to_a
    end

    def update
      save_product(:edit)
    end

    def destroy
      @product.destroy!
      refresh_public_pages!
      redirect_to admin_products_path, notice: "已删除「#{@product.name}」。注意：如果它还在 config/data/alternatives.yml 里，下次导入会重新出现。"
    end

    private

    def set_product
      @product = Product.find_by(slug: params[:id]) || Product.find(params[:id])
    end

    def save_product(template)
      p = params.require(:product)
      @product.assign_attributes(
        slug: p[:slug].to_s.strip.downcase, name: p[:name].to_s.strip, domain: p[:domain].presence,
        product_group_id: p[:product_group_id].presence, position: p[:position].to_i, hidden: p[:hidden] == "1",
        aliases: list(p[:aliases], keep_case: true), curated: repo_names(p[:curated]), excluded: repo_names(p[:excluded]),
        manually_edited: true
      )
      @product.errors.add(:base, "slug 只能用小写字母、数字和连字符") unless @product.slug.match?(/\A[a-z0-9][a-z0-9-]*\z/)
      @product.errors.add(:base, "名称不能为空") if @product.name.blank?
      if @product.errors.none? && @product.save
        Pipeline::AlternativesMatcher.new.run
        refresh_public_pages!
        missing = Pipeline::AlternativesMatcher.missing_curated & @product.curated
        note = missing.any? ? " 这些项目还不在数据库里，会在每小时同步时自动从 GitHub 导入：#{missing.join('、')}" : ""
        redirect_to edit_admin_product_path(@product), notice: "已保存「#{@product.name}」，替代项目已更新。#{note}"
      else
        @links = @product.persisted? ? @product.product_alternatives.includes(:repository).to_a : []
        render template, status: :unprocessable_entity
      end
    rescue ActiveRecord::RecordNotUnique
      @product.errors.add(:base, "slug 已被使用")
      @links = []
      render template, status: :unprocessable_entity
    end

    def list(text, keep_case: false)
      text.to_s.split(/[,\n，、]/).map(&:strip).reject(&:empty?).then { keep_case ? _1 : _1.map(&:downcase) }.uniq
    end

    # Accepts owner/repo or GitHub URLs, one per line.
    def repo_names(text)
      text.to_s.split(/[\s,，、]+/).filter_map { _1[%r{(?:github\.com/)?([\w.-]+/[\w.-]+?)(?:\.git)?/?\z}, 1] }.uniq
    end
  end
end
