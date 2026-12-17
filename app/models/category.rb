class Category < ApplicationRecord
  belongs_to :parent, class_name: "Category", optional: true
  has_many :children, -> { order(:position) }, class_name: "Category", foreign_key: :parent_id, dependent: :nullify
  has_many :repo_categories, dependent: :delete_all
  has_many :primary_repositories, class_name: "Repository", foreign_key: :primary_category_id, dependent: :nullify
  has_many :repositories, through: :repo_categories
  has_many :daily_stats, class_name: "CategoryDailyStat", dependent: :delete_all

  scope :roots, -> { where(parent_id: nil).order(:position) }

  def to_param = slug

  def name(locale = I18n.locale)
    names[locale.to_s].presence || names["en"] || slug.titleize
  end

  # All category ids under this one (itself + children), for listing queries.
  def subtree_ids
    @subtree_ids ||= [id] + children.ids
  end

  def self.cached_roots
    Rails.cache.fetch(["categories/roots", maximum(:updated_at)], expires_in: 1.hour) do
      roots.includes(:children).to_a
    end
  end
end
