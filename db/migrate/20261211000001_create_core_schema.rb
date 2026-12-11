class CreateCoreSchema < ActiveRecord::Migration[8.1]
  def up
    enable_extension "pg_trgm"

    create_table :categories do |t|
      t.string  :slug, null: false
      t.references :parent, foreign_key: { to_table: :categories }
      t.string  :icon
      t.integer :position, null: false, default: 0
      t.jsonb   :names, null: false, default: {}        # { "en" => "AI", "zh" => "人工智能", ... }
      t.string  :topics, array: true, null: false, default: []   # GitHub topics that map here
      t.string  :keywords, array: true, null: false, default: [] # description keywords
      # Precomputed stats (refreshed by ComputeStatsJob), read directly by pages.
      t.integer :repos_count, null: false, default: 0
      t.bigint  :stars_total, null: false, default: 0
      t.integer :stars_7d, null: false, default: 0
      t.integer :stars_30d, null: false, default: 0
      t.integer :active_count, null: false, default: 0
      t.timestamps
    end
    add_index :categories, :slug, unique: true

    create_table :repositories do |t|
      t.bigint   :github_id, null: false
      t.string   :full_name, null: false
      t.string   :owner, null: false
      t.string   :name, null: false
      t.text     :description
      t.string   :homepage
      t.string   :language
      t.string   :topics, array: true, null: false, default: []
      t.string   :license
      t.string   :owner_avatar_url
      t.integer  :stars, null: false, default: 0
      t.integer  :forks, null: false, default: 0
      t.integer  :open_issues, null: false, default: 0
      t.boolean  :archived, null: false, default: false
      t.boolean  :is_fork, null: false, default: false
      t.datetime :gh_created_at
      t.datetime :gh_pushed_at
      # Growth, rolled up hourly from repo_daily_stats so pages never aggregate.
      t.integer  :stars_1d, null: false, default: 0
      t.integer  :stars_7d, null: false, default: 0
      t.integer  :stars_30d, null: false, default: 0
      t.integer  :forks_7d, null: false, default: 0
      t.integer  :history_days, null: false, default: 0   # days of daily history we hold
      t.integer  :history_hours, null: false, default: 0  # hours covered by the rolling-24h figure
      # Quality score 0..100 and its parts.
      t.integer  :score, null: false, default: 0
      t.integer  :score_momentum, null: false, default: 0
      t.integer  :score_maintenance, null: false, default: 0
      t.integer  :score_community, null: false, default: 0
      t.integer  :score_docs, null: false, default: 0
      t.integer  :score_reliability, null: false, default: 0
      t.boolean  :anomaly, null: false, default: false
      t.string   :anomaly_reason
      t.references :primary_category, foreign_key: { to_table: :categories }
      t.boolean  :beginner_friendly, null: false, default: false
      t.string   :readme_digest
      t.datetime :synced_at
      t.timestamps
    end
    add_index :repositories, :github_id, unique: true
    add_index :repositories, "lower(full_name)", unique: true, name: "index_repositories_on_lower_full_name"
    # Listing indexes: every list page is one index range scan.
    add_index :repositories, [:score, :id], order: { score: :desc, id: :desc }, where: "archived = false"
    add_index :repositories, [:stars_1d, :id], order: { stars_1d: :desc, id: :desc }, where: "archived = false AND anomaly = false"
    add_index :repositories, [:stars_7d, :id], order: { stars_7d: :desc, id: :desc }, where: "archived = false AND anomaly = false"
    add_index :repositories, [:stars_30d, :id], order: { stars_30d: :desc, id: :desc }, where: "archived = false AND anomaly = false"
    add_index :repositories, [:stars, :id], order: { stars: :desc, id: :desc }
    add_index :repositories, [:primary_category_id, :score]
    add_index :repositories, :language
    add_index :repositories, :gh_created_at
    add_index :repositories, :topics, using: :gin
    add_index :repositories, :full_name, using: :gin, opclass: :gin_trgm_ops, name: "index_repositories_on_full_name_trgm"
    add_index :repositories, :description, using: :gin, opclass: :gin_trgm_ops, name: "index_repositories_on_description_trgm"

    create_table :repo_categories do |t|
      t.references :repository, null: false, foreign_key: { on_delete: :cascade }
      t.references :category, null: false, foreign_key: { on_delete: :cascade }
      t.boolean :primary, null: false, default: false
    end
    add_index :repo_categories, [:category_id, :repository_id], unique: true

    create_table :repo_translations do |t|
      t.references :repository, null: false, foreign_key: { on_delete: :cascade }
      t.string :locale, null: false
      t.string :tagline           # one sentence
      t.text   :what              # what it is
      t.text   :audience          # who it is for
      t.string :difficulty        # easy | medium | hard
      t.boolean :reviewed, null: false, default: false
      t.string :source_digest     # README digest it was generated from
      t.timestamps
    end
    add_index :repo_translations, [:repository_id, :locale], unique: true
    add_index :repo_translations, :tagline, using: :gin, opclass: :gin_trgm_ops, name: "index_repo_translations_on_tagline_trgm"

    # Daily time series, range-partitioned by month: queries touch only the months
    # they need, and old months can be summarised and detached cheaply.
    execute <<~SQL
      CREATE TABLE repo_daily_stats (
        repository_id bigint  NOT NULL REFERENCES repositories(id) ON DELETE CASCADE,
        day           date    NOT NULL,
        stars         integer NOT NULL,
        forks         integer,            -- NULL for days rebuilt from stargazer history
        open_issues   integer,
        PRIMARY KEY (repository_id, day)
      ) PARTITION BY RANGE (day);
      CREATE INDEX index_repo_daily_stats_on_day ON repo_daily_stats USING brin (day);
    SQL

    # Hourly star counts for the last ~48h: gives a true rolling 24h for the "today" board.
    create_table :repo_hourly_snapshots, id: false do |t|
      t.references :repository, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.datetime :taken_at, null: false
      t.integer  :stars, null: false
    end
    execute "ALTER TABLE repo_hourly_snapshots ADD PRIMARY KEY (repository_id, taken_at)"
    add_index :repo_hourly_snapshots, :taken_at

    # Ranking results, precomputed; pages read one (board, rank) range.
    create_table :ranking_entries do |t|
      t.string  :board, null: false        # e.g. "day", "week:cat:ai", "new:lang:rust"
      t.date    :snapshot_on, null: false
      t.integer :rank, null: false
      t.integer :prev_rank
      t.integer :value, null: false        # stars gained in the window
      t.references :repository, null: false, foreign_key: { on_delete: :cascade }, index: false
    end
    add_index :ranking_entries, [:board, :snapshot_on, :rank], unique: true
    add_index :ranking_entries, [:repository_id, :board]

    create_table :category_daily_stats, id: false do |t|
      t.references :category, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.date    :day, null: false
      t.integer :repos_count, null: false
      t.bigint  :stars_total, null: false
      t.integer :stars_gained, null: false
    end
    execute "ALTER TABLE category_daily_stats ADD PRIMARY KEY (category_id, day)"

    create_table :sync_states do |t|
      t.string :key, null: false
      t.jsonb  :data, null: false, default: {}
      t.timestamps
    end
    add_index :sync_states, :key, unique: true
  end

  def down
    drop_table :sync_states
    drop_table :category_daily_stats
    drop_table :ranking_entries
    drop_table :repo_hourly_snapshots
    execute "DROP TABLE repo_daily_stats"
    drop_table :repo_translations
    drop_table :repo_categories
    drop_table :repositories
    drop_table :categories
  end
end
