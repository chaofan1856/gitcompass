module Seeds
  # Loads config/data/alternatives.yml: product groups and products with their curated
  # open-source alternatives. Products and groups edited in /admin are left alone.
  module Alternatives
    FILE = Rails.root.join("config/data/alternatives.yml")

    def self.load!(file = FILE)
      data = YAML.load_file(file)
      groups = {}
      data.fetch("groups").each_with_index do |g, i|
        group = ProductGroup.find_or_initialize_by(slug: g.fetch("slug"))
        names = g.fetch("names")
        raise ArgumentError, "#{g["slug"]}: need #{SiteLocales::ALL.size} names" unless names.size == SiteLocales::ALL.size
        group.update!(names: SiteLocales::ALL.zip(names.map(&:to_s)).to_h, position: i) unless group.manually_edited?
        groups[group.slug] = group
      end
      seen = []
      data.fetch("products").each_with_index do |p, i|
        product = Product.find_or_initialize_by(slug: p.fetch("slug"))
        seen << product.slug
        next if product.manually_edited? && product.persisted?
        product.update!(name: p.fetch("name"), aliases: Array(p["aliases"]).map(&:to_s), domain: p["domain"],
                        product_group: groups.fetch(p.fetch("group")), position: i,
                        curated: Array(p["alternatives"]).map(&:to_s).select { _1.include?("/") }.uniq,
                        excluded: Array(p["excluded"]).map(&:to_s))
      end
      Product.where.not(slug: seen).where(manually_edited: false).destroy_all
      Product.count
    end
  end
end
