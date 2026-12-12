class AddManualOverrides < ActiveRecord::Migration[8.1]
  def change
    # A category changed in the admin is no longer overwritten by the YAML taxonomy.
    add_column :categories, :manually_edited, :boolean, default: false, null: false
    # nil = automatic detection; true/false = an editor's decision.
    add_column :repositories, :anomaly_override, :boolean
    add_index :repositories, :category_locked, where: "category_locked"
    add_index :repositories, :hidden, where: "hidden"
  end
end
