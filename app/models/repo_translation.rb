class RepoTranslation < ApplicationRecord
  DIFFICULTIES = %w[easy medium hard].freeze
  belongs_to :repository, touch: true
  validates :locale, inclusion: { in: ->(_) { I18n.available_locales.map(&:to_s) } }
end
