module Seeds
  module Categories
    LOCALES = SiteLocales::ALL

    def self.load!(path = Rails.root.join("config/data/categories.yml"))
      YAML.load_file(path).each_with_index do |root, i|
        parent = upsert(root, nil, i)
        Array(root["children"]).each_with_index { |child, j| upsert(child, parent, j) }
      end
    end

    def self.upsert(data, parent, position)
      cat = Category.find_or_initialize_by(slug: data.fetch("slug"))
      cat.update!(parent: parent, position: position, icon: data["icon"] || parent&.icon,
                  names: LOCALES.zip(data.fetch("names")).to_h,
                  topics: Array(data["topics"]).map(&:downcase).uniq,
                  keywords: Array(data["keywords"]).map(&:downcase).uniq)
      cat
    end
  end
end
