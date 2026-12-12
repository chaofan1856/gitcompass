class AddStrongKeywordsToCategories < ActiveRecord::Migration[8.1]
  def change
    add_column :categories, :strong_keywords, :string, array: true, default: [], null: false
    # Manual maintenance: a locked repository keeps the categories an editor set;
    # a hidden one is left out of every public list; ai_category is the model's pick.
    add_column :repositories, :category_locked, :boolean, default: false, null: false
    add_column :repositories, :hidden, :boolean, default: false, null: false
    add_column :repositories, :ai_category, :string
  end
end
