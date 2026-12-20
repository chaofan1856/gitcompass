class Repository < ApplicationRecord
  belongs_to :primary_category, class_name: "Category", optional: true
  has_many :repo_categories, dependent: :delete_all
  has_many :categories, through: :repo_categories
  has_many :translations, class_name: "RepoTranslation", dependent: :delete_all
  has_many :daily_stats, -> { order(:day) }, class_name: "RepoDailyStat", dependent: :delete_all
  has_many :product_alternatives, dependent: :delete_all
  has_many :alternative_to, -> { visible.order(:position) }, through: :product_alternatives, source: :product

  scope :listed, -> { where(archived: false, hidden: false) }
  scope :clean, -> { listed.where(anomaly: false) }
  scope :created_within, ->(days) { where(gh_created_at: days.days.ago..) }
  scope :in_categories, ->(ids) { where(id: RepoCategory.where(category_id: ids).select(:repository_id)) }

  NEW_DAYS = 90

  def to_param = full_name

  def self.find_by_full_name!(owner, name)
    find_by!("lower(full_name) = ?", "#{owner}/#{name}".downcase)
  end

  def github_url = "https://github.com/#{full_name}"
  def new? = gh_created_at.present? && gh_created_at > NEW_DAYS.days.ago

  def translation(locale = I18n.locale)
    loaded = translations.loaded? ? translations : translations.to_a
    loaded.find { |t| t.locale == locale.to_s } || loaded.find { |t| t.locale == "en" }
  end

  # One-line summary in the visitor's language, falling back to GitHub's description.
  def tagline(locale = I18n.locale)
    translation(locale)&.tagline.presence || description.to_s.strip.presence
  end

  def ai_summary?(locale = I18n.locale)
    translations.any? { |t| t.locale == locale.to_s && t.tagline.present? }
  end

  def score_label
    case score
    when 85.. then :excellent
    when 70...85 then :good
    when 50...70 then :fair
    else :low
    end
  end

  def similar(limit: 4)
    return Repository.none unless primary_category_id
    Repository.listed.where(primary_category_id: primary_category_id).where.not(id: id)
              .where("topics && ARRAY[?]::varchar[]", topics.presence || [""])
              .order(score: :desc).limit(limit)
              .presence || Repository.listed.where(primary_category_id: primary_category_id)
                                     .where.not(id: id).order(score: :desc).limit(limit)
  end

  def safe_homepage = Github::Discovery.safe_url(homepage)

  # Case-insensitive lookup that also follows GitHub renames/transfers
  # (e.g. facebook/react -> react/react). A definite answer from GitHub is cached for a
  # day; a temporary failure (rate limit, timeout) is not, so it cannot hide a page for a day.
  GH_LOOKUPS_PER_MINUTE = 30

  def self.find_by_name_or_moved(full_name)
    full = full_name.to_s.downcase
    return nil unless full.match?(%r{\A[\w.-]{1,100}/[\w.-]{1,100}\z})
    find_by("lower(full_name) = ?", full) || begin
      gh_id = Rails.cache.fetch(["gh-moved", full], expires_in: 1.day, skip_nil: true) do
        # Made-up names cost a GitHub call each; past the budget they just 404 for now.
        next nil if AppCache.bump_counter("gh-moved-budget:#{Time.current.to_i / 60}", expires_in: 2.minutes) > GH_LOOKUPS_PER_MINUTE
        Github::Client.new(timeouts: [3, 6]).repository!(full)["id"].to_i
      rescue Github::Client::NotFound
        0
      rescue Github::Client::Error
        nil
      end
      find_by(github_id: gh_id) if gh_id.to_i.positive?
    end
  end
end
