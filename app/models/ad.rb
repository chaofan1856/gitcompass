# A sponsored message. Pages are cached for everyone, so every eligible ad is rendered and
# the browser shows one at random (weighted); see application.js.
class Ad < ApplicationRecord
  PLACEMENTS = { "site" => "全站固定（每个页面菜单下方）", "repo" => "项目详情页（介绍右侧）" }.freeze

  validates :title, presence: true, length: { maximum: 80 }
  validates :body, length: { maximum: 200 }
  validates :cta, length: { maximum: 20 }
  validates :weight, numericality: { in: 1..100 }
  validates :link_url, presence: true, format: { with: %r{\Ahttps?://\S+\z}, message: "必须是 http:// 或 https:// 开头的网址" }
  validates :image_url, format: { with: %r{\Ahttps?://\S+\z}, message: "必须是 http:// 或 https:// 开头的网址" }, allow_blank: true
  validate { errors.add(:placements, "至少选一个广告位") if placements.reject(&:blank?).empty? }

  scope :live, -> {
    where(active: true).where("starts_on IS NULL OR starts_on <= ?", Date.current).where("ends_on IS NULL OR ends_on >= ?", Date.current)
  }

  def self.for(placement, locale)
    Rails.cache.fetch(["ads", placement, locale, maximum(:updated_at), count, Date.current], expires_in: 1.hour) do
      live.where("? = ANY(placements)", placement).where("locales = '{}' OR ? = ANY(locales)", locale.to_s).order(:id).to_a
    end
  end

  # Shown on /advertise and by the house ad that fills a slot with no paid ads.
  def self.contact
    SyncState["ad_contact"].slice("email", "wechat").transform_values { _1.to_s.strip }
  end

  def status
    return "已停用" unless active
    return "未开始" if starts_on && starts_on > Date.current
    return "已结束" if ends_on && ends_on < Date.current
    "投放中"
  end
end
