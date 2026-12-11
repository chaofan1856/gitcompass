# Ten site languages. English is the default and has no URL prefix; every other
# language lives under its own prefix (/zh, /ja, ...) so each has its own indexable URLs.
Rails.application.config.i18n.available_locales = %i[en zh zh-TW ja ko es pt de fr ru]
Rails.application.config.i18n.default_locale = :en
Rails.application.config.i18n.fallbacks = [:en]

module SiteLocales
  ALL = %w[en zh zh-TW ja ko es pt de fr ru].freeze
  PREFIXED = (ALL - ["en"]).freeze
  # BCP 47 tags used for <html lang>, hreflang and og:locale.
  HREFLANG = { "en" => "en", "zh" => "zh-Hans", "zh-TW" => "zh-Hant", "ja" => "ja", "ko" => "ko",
               "es" => "es", "pt" => "pt-BR", "de" => "de", "fr" => "fr", "ru" => "ru" }.freeze
  OG = { "en" => "en_US", "zh" => "zh_CN", "zh-TW" => "zh_TW", "ja" => "ja_JP", "ko" => "ko_KR",
         "es" => "es_ES", "pt" => "pt_BR", "de" => "de_DE", "fr" => "fr_FR", "ru" => "ru_RU" }.freeze
  NATIVE = { "en" => "English", "zh" => "简体中文", "zh-TW" => "繁體中文", "ja" => "日本語", "ko" => "한국어",
             "es" => "Español", "pt" => "Português", "de" => "Deutsch", "fr" => "Français", "ru" => "Русский" }.freeze
  # Language each prompt should be written in (used by the AI summariser).
  ENGLISH_NAME = { "en" => "English", "zh" => "Simplified Chinese", "zh-TW" => "Traditional Chinese",
                   "ja" => "Japanese", "ko" => "Korean", "es" => "Spanish", "pt" => "Brazilian Portuguese",
                   "de" => "German", "fr" => "French", "ru" => "Russian" }.freeze

  def self.from_accept_language(header)
    return nil if header.blank?
    header.split(",").map { |part| part.split(";").first.strip }.each do |tag|
      t = tag.downcase
      return "zh-TW" if t.start_with?("zh-tw", "zh-hk", "zh-mo", "zh-hant")
      return "zh" if t.start_with?("zh")
      base = t.split("-").first
      return base if ALL.include?(base)
    end
    nil
  end
end
