class AddCategoryDigestToRepositories < ActiveRecord::Migration[8.1]
  def change
    # Fingerprint of the classifier inputs (rules + name/description/topics/AI hint) at the
    # last classification; unchanged projects are skipped on the next run.
    add_column :repositories, :category_digest, :string
  end
end
