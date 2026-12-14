class CreateAlternatives < ActiveRecord::Migration[8.1]
  def change
    create_table :product_groups do |t|
      t.string :slug, null: false, index: { unique: true }
      t.jsonb :names, null: false, default: {}
      t.integer :position, null: false, default: 0
      t.boolean :manually_edited, null: false, default: false
      t.timestamps
    end

    # Commercial software that people look for open-source replacements of.
    create_table :products do |t|
      t.string :slug, null: false, index: { unique: true }
      t.string :name, null: false
      t.string :aliases, array: true, null: false, default: []
      t.string :domain
      t.references :product_group, foreign_key: { on_delete: :nullify }
      t.integer :position, null: false, default: 0
      t.string :curated, array: true, null: false, default: []   # GitHub full names, best first
      t.string :excluded, array: true, null: false, default: []  # never matched automatically
      t.boolean :manually_edited, null: false, default: false
      t.boolean :hidden, null: false, default: false
      t.integer :repos_count, null: false, default: 0
      t.bigint :stars_total, null: false, default: 0
      t.timestamps
    end

    # Rebuilt by Pipeline::AlternativesMatcher on every compute.
    create_table :product_alternatives do |t|
      t.references :product, null: false, foreign_key: { on_delete: :cascade }
      t.references :repository, null: false, foreign_key: { on_delete: :cascade }
      t.string :source, null: false, default: "curated" # curated | auto
      t.integer :position, null: false, default: 0
      t.index %i[product_id repository_id], unique: true
    end
  end
end
