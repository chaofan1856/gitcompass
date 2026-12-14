class CreateAds < ActiveRecord::Migration[8.1]
  def change
    create_table :ads do |t|
      t.string :title, null: false
      t.text :body
      t.string :image_url
      t.string :link_url, null: false
      t.string :cta
      t.string :placements, array: true, null: false, default: %w[site repo] # site: fixed on every page; repo: project pages
      t.string :locales, array: true, null: false, default: []                # empty = every language
      t.integer :weight, null: false, default: 1                              # relative chance of being shown
      t.boolean :active, null: false, default: true
      t.date :starts_on
      t.date :ends_on
      t.bigint :clicks, null: false, default: 0
      t.timestamps
    end
  end
end
