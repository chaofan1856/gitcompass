module Admin
  class AdsController < BaseController
    before_action :set_ad, only: %i[edit update destroy]

    def index
      @ads = Ad.order(active: :desc, id: :desc).to_a
    end

    def new
      @ad = Ad.new
    end

    def create
      @ad = Ad.new(ad_params)
      save(:new)
    end

    def edit; end

    def update
      @ad.assign_attributes(ad_params)
      save(:edit)
    end

    def destroy
      @ad.destroy!
      refresh_public_pages!
      redirect_to admin_ads_path, notice: "已删除广告「#{@ad.title}」。", status: :see_other
    end

    private

    def set_ad = @ad = Ad.find(params[:id])

    def save(template)
      if @ad.save
        refresh_public_pages!
        redirect_to admin_ads_path, notice: "已保存广告「#{@ad.title}」，网站已更新。", status: :see_other
      else
        render template, status: :unprocessable_entity
      end
    end

    def ad_params
      p = params.require(:ad).permit(:title, :body, :image_url, :link_url, :cta, :weight, :active, :starts_on, :ends_on, placements: [], locales: [])
      p[:placements] = Array(p[:placements]).reject(&:blank?) & Ad::PLACEMENTS.keys
      p[:locales] = Array(p[:locales]).reject(&:blank?) & SiteLocales::ALL
      %i[title body image_url link_url cta].each { |k| p[k] = p[k].to_s.strip.presence if p.key?(k) }
      p
    end
  end
end
