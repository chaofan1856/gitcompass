module Admin
  class CategoriesController < BaseController
    before_action :set_category, only: %i[edit update destroy]

    def index
      @roots = Category.roots.includes(:children).to_a
    end

    def new
      @category = Category.new(parent_id: params[:parent_id], names: {})
    end

    def create
      @category = Category.new
      save_category("分类已创建")
    end

    def edit; end

    def update
      save_category("分类已保存")
    end

    def destroy
      if @category.children.exists?
        redirect_to admin_categories_path, alert: "请先删除或移走「#{@category.name}」下的子分类。", status: :see_other
        return
      end
      Repository.where(primary_category_id: @category.id).update_all(primary_category_id: @category.parent_id)
      @category.destroy!
      recompute_later!
      refresh_public_pages!
      redirect_to admin_categories_path, notice: "已删除「#{@category.name}」，项目会在重新计算后归入其他分类。", status: :see_other
    end

    # The whole taxonomy as YAML, in the format of config/data/categories/*.yml,
    # so admin changes can be committed back to the repository.
    def export
      roots = Category.roots.includes(:children).map { serialize(_1) }
      send_data roots.to_yaml(line_width: -1), filename: "categories-#{Date.current}.yml", type: "text/yaml"
    end

    private

    def set_category
      @category = Category.find_by(slug: params[:id]) || Category.find(params[:id])
    end

    def save_category(notice)
      p = params.require(:category)
      @category.assign_attributes(
        slug: p[:slug].to_s.strip.downcase, icon: p[:icon].presence, position: p[:position].to_i,
        parent_id: p[:parent_id].presence,
        names: SiteLocales::ALL.index_with { p.dig(:names, _1).to_s.strip }.compact_blank,
        topics: split_words(p[:topics]), keywords: split_words(p[:keywords]), strong_keywords: split_words(p[:strong_keywords]),
        manually_edited: true
      )
      @category.errors.add(:slug, "只能用小写字母、数字和连字符") unless @category.slug.match?(/\A[a-z0-9][a-z0-9-]*\z/)
      @category.errors.add(:names, "英文名称必填") if @category.names["en"].blank?
      @category.errors.add(:parent_id, "只支持两级分类") if @category.parent&.parent_id || (@category.parent_id && @category.persisted? && @category.children.exists?)
      @category.errors.add(:parent_id, "不能选自己") if @category.persisted? && @category.parent_id == @category.id
      if @category.errors.none? && @category.save
        if params[:recategorize] == "1"
          recompute_later!
          notice += "，已加入重新分类队列"
        end
        refresh_public_pages!
        redirect_to admin_categories_path, notice: notice, status: :see_other
      else
        render (@category.persisted? ? :edit : :new), status: :unprocessable_entity
      end
    rescue ActiveRecord::RecordNotUnique
      @category.errors.add(:slug, "已被占用")
      render (@category.persisted? ? :edit : :new), status: :unprocessable_entity
    end

    def serialize(c)
      h = { "slug" => c.slug }
      h["icon"] = c.icon if c.icon.present? && (c.parent_id.nil? || c.icon != c.parent&.icon)
      h["names"] = SiteLocales::ALL.map { c.names[_1].presence || c.names["en"] }
      h["topics"] = c.topics if c.topics.any?
      h["keywords"] = c.keywords if c.keywords.any?
      h["strong"] = c.strong_keywords if c.strong_keywords.any?
      h["children"] = c.children.map { serialize(_1) } if c.parent_id.nil? && c.children.any?
      h
    end
  end
end
