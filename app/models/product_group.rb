class ProductGroup < ApplicationRecord
  has_many :products, -> { where(hidden: false).order(:position) }, dependent: :nullify

  def to_param = slug

  def name(locale = I18n.locale)
    names[locale.to_s].presence || names["en"] || slug.titleize
  end
end
