# rails-i18n names some locales differently from the site's codes ("zh" is shipped
# as "zh-CN"; Brazilian Portuguese as "pt-BR"). Load their date, time and number
# formats under the site's codes.
Rails.application.config.after_initialize do
  spec = Gem.loaded_specs["rails-i18n"]
  next unless spec
  { zh: "zh-CN", pt: "pt-BR" }.each do |ours, theirs|
    file = File.join(spec.full_gem_path, "rails/locale/#{theirs}.yml")
    next unless File.exist?(file)
    data = YAML.load_file(file)[theirs]
    I18n.backend.store_translations(ours, data.slice("date", "time", "datetime", "number", "support", "helpers"))
  end
end
