module Seeds
  # Loads the taxonomy from config/data/categories/*.yml (one top-level category per
  # file, in file-name order). Categories no longer in the files are removed.
  module Categories
    LOCALES = SiteLocales::ALL
    DIR = Rails.root.join("config/data/categories")

    def self.load!(dir = DIR)
      seen = []
      roots = Dir[File.join(dir, "*.yml")].sort.flat_map { Array.wrap(YAML.load_file(_1)) } # a file holds one root or a list
      roots.each_with_index do |root, i|
        parent = upsert(root, nil, i)
        seen << parent.id
        Array(root["children"]).each_with_index { |child, j| seen << upsert(child, parent, j).id }
      end
      # Categories created or edited in the admin stay until removed there.
      Category.where.not(id: seen).where(manually_edited: false).destroy_all if seen.any?
    end

    def self.upsert(data, parent, position)
      cat = Category.find_or_initialize_by(slug: data.fetch("slug"))
      return cat if cat.manually_edited? # the admin's version wins
      names = data.fetch("names")
      raise ArgumentError, "#{data["slug"]}: need #{LOCALES.size} names" unless names.size == LOCALES.size
      cat.update!(parent: parent, position: position, icon: data["icon"] || parent&.icon,
                  names: LOCALES.zip(names).to_h,
                  topics: words(data["topics"]), keywords: words(data["keywords"]),
                  strong_keywords: words(data["strong"]))
      cat
    end

    def self.words(list) = Array(list).map { _1.to_s.downcase.strip }.reject(&:empty?).uniq
  end
end
