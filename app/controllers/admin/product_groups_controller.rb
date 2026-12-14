module Admin
  class ProductGroupsController < BaseController
    def edit
      @group = ProductGroup.find_by(slug: params[:id]) || ProductGroup.find(params[:id])
    end

    def update
      @group = ProductGroup.find_by(slug: params[:id]) || ProductGroup.find(params[:id])
      names = params.require(:names).permit(*SiteLocales::ALL).to_h.transform_values(&:strip).reject { _2.empty? }
      return redirect_to(edit_admin_product_group_path(@group), alert: "英文名称不能为空") if names["en"].blank?
      @group.update!(names: names, position: params[:position].to_i, manually_edited: true)
      refresh_public_pages!
      redirect_to admin_products_path(anchor: @group.slug), notice: "已保存分组「#{@group.name}」。"
    end
  end
end
