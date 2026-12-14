# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_12_14_000003) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"
  enable_extension "pg_trgm"

  create_table "ads", force: :cascade do |t|
    t.string "title", null: false
    t.text "body"
    t.string "image_url"
    t.string "link_url", null: false
    t.string "cta"
    t.string "placements", default: ["site", "repo"], null: false, array: true
    t.string "locales", default: [], null: false, array: true
    t.integer "weight", default: 1, null: false
    t.boolean "active", default: true, null: false
    t.date "starts_on"
    t.date "ends_on"
    t.bigint "clicks", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
  end

  create_table "categories", force: :cascade do |t|
    t.string "slug", null: false
    t.bigint "parent_id"
    t.string "icon"
    t.integer "position", default: 0, null: false
    t.jsonb "names", default: {}, null: false
    t.string "topics", default: [], null: false, array: true
    t.string "keywords", default: [], null: false, array: true
    t.integer "repos_count", default: 0, null: false
    t.bigint "stars_total", default: 0, null: false
    t.integer "stars_7d", default: 0, null: false
    t.integer "stars_30d", default: 0, null: false
    t.integer "active_count", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.string "strong_keywords", default: [], null: false, array: true
    t.boolean "manually_edited", default: false, null: false
    t.index ["parent_id"], name: "index_categories_on_parent_id"
    t.index ["slug"], name: "index_categories_on_slug", unique: true
  end

  create_table "category_daily_stats", primary_key: ["category_id", "day"], force: :cascade do |t|
    t.bigint "category_id", null: false
    t.date "day", null: false
    t.integer "repos_count", null: false
    t.bigint "stars_total", null: false
    t.integer "stars_gained", null: false
  end

  create_table "product_alternatives", force: :cascade do |t|
    t.bigint "product_id", null: false
    t.bigint "repository_id", null: false
    t.string "source", default: "curated", null: false
    t.integer "position", default: 0, null: false
    t.index ["product_id", "repository_id"], name: "index_product_alternatives_on_product_id_and_repository_id", unique: true
    t.index ["product_id"], name: "index_product_alternatives_on_product_id"
    t.index ["repository_id"], name: "index_product_alternatives_on_repository_id"
  end

  create_table "product_groups", force: :cascade do |t|
    t.string "slug", null: false
    t.jsonb "names", default: {}, null: false
    t.integer "position", default: 0, null: false
    t.boolean "manually_edited", default: false, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["slug"], name: "index_product_groups_on_slug", unique: true
  end

  create_table "products", force: :cascade do |t|
    t.string "slug", null: false
    t.string "name", null: false
    t.string "aliases", default: [], null: false, array: true
    t.string "domain"
    t.bigint "product_group_id"
    t.integer "position", default: 0, null: false
    t.string "curated", default: [], null: false, array: true
    t.string "excluded", default: [], null: false, array: true
    t.boolean "manually_edited", default: false, null: false
    t.boolean "hidden", default: false, null: false
    t.integer "repos_count", default: 0, null: false
    t.bigint "stars_total", default: 0, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["product_group_id"], name: "index_products_on_product_group_id"
    t.index ["slug"], name: "index_products_on_slug", unique: true
  end

  create_table "ranking_entries", force: :cascade do |t|
    t.string "board", null: false
    t.date "snapshot_on", null: false
    t.integer "rank", null: false
    t.integer "prev_rank"
    t.integer "value", null: false
    t.bigint "repository_id", null: false
    t.index ["board", "snapshot_on", "rank"], name: "index_ranking_entries_on_board_and_snapshot_on_and_rank", unique: true
    t.index ["repository_id", "board"], name: "index_ranking_entries_on_repository_id_and_board"
  end

  create_table "repo_categories", force: :cascade do |t|
    t.bigint "repository_id", null: false
    t.bigint "category_id", null: false
    t.boolean "primary", default: false, null: false
    t.index ["category_id", "repository_id"], name: "index_repo_categories_on_category_id_and_repository_id", unique: true
    t.index ["category_id"], name: "index_repo_categories_on_category_id"
    t.index ["repository_id"], name: "index_repo_categories_on_repository_id"
  end

  create_table "repo_daily_stats", primary_key: ["repository_id", "day"], options: "PARTITION BY RANGE (day)", force: :cascade do |t|
    t.bigint "repository_id", null: false
    t.date "day", null: false
    t.integer "stars", null: false
    t.integer "forks"
    t.integer "open_issues"
    t.index ["day"], name: "index_repo_daily_stats_on_day", using: :brin
  end

  create_table "repo_daily_stats_2026_11", primary_key: ["repository_id", "day"], options: "INHERITS (repo_daily_stats)", force: :cascade do |t|
    t.bigint "repository_id", null: false
    t.date "day", null: false
    t.integer "stars", null: false
    t.integer "forks"
    t.integer "open_issues"
    t.index ["day"], name: "repo_daily_stats_2026_11_day_idx", using: :brin
  end

  create_table "repo_daily_stats_2026_12", primary_key: ["repository_id", "day"], options: "INHERITS (repo_daily_stats)", force: :cascade do |t|
    t.bigint "repository_id", null: false
    t.date "day", null: false
    t.integer "stars", null: false
    t.integer "forks"
    t.integer "open_issues"
    t.index ["day"], name: "repo_daily_stats_2026_12_day_idx", using: :brin
  end

  create_table "repo_daily_stats_2027_01", primary_key: ["repository_id", "day"], options: "INHERITS (repo_daily_stats)", force: :cascade do |t|
    t.bigint "repository_id", null: false
    t.date "day", null: false
    t.integer "stars", null: false
    t.integer "forks"
    t.integer "open_issues"
    t.index ["day"], name: "repo_daily_stats_2027_01_day_idx", using: :brin
  end

  create_table "repo_hourly_snapshots", primary_key: ["repository_id", "taken_at"], force: :cascade do |t|
    t.bigint "repository_id", null: false
    t.datetime "taken_at", null: false
    t.integer "stars", null: false
    t.index ["taken_at"], name: "index_repo_hourly_snapshots_on_taken_at"
  end

  create_table "repo_translations", force: :cascade do |t|
    t.bigint "repository_id", null: false
    t.string "locale", null: false
    t.string "tagline"
    t.text "what"
    t.text "audience"
    t.string "difficulty"
    t.boolean "reviewed", default: false, null: false
    t.string "source_digest"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["repository_id", "locale"], name: "index_repo_translations_on_repository_id_and_locale", unique: true
    t.index ["repository_id"], name: "index_repo_translations_on_repository_id"
    t.index ["tagline"], name: "index_repo_translations_on_tagline_trgm", opclass: :gin_trgm_ops, using: :gin
  end

  create_table "repositories", force: :cascade do |t|
    t.bigint "github_id", null: false
    t.string "full_name", null: false
    t.string "owner", null: false
    t.string "name", null: false
    t.text "description"
    t.string "homepage"
    t.string "language"
    t.string "topics", default: [], null: false, array: true
    t.string "license"
    t.string "owner_avatar_url"
    t.integer "stars", default: 0, null: false
    t.integer "forks", default: 0, null: false
    t.integer "open_issues", default: 0, null: false
    t.boolean "archived", default: false, null: false
    t.boolean "is_fork", default: false, null: false
    t.datetime "gh_created_at"
    t.datetime "gh_pushed_at"
    t.integer "stars_1d", default: 0, null: false
    t.integer "stars_7d", default: 0, null: false
    t.integer "stars_30d", default: 0, null: false
    t.integer "forks_7d", default: 0, null: false
    t.integer "history_days", default: 0, null: false
    t.integer "history_hours", default: 0, null: false
    t.integer "score", default: 0, null: false
    t.integer "score_momentum", default: 0, null: false
    t.integer "score_maintenance", default: 0, null: false
    t.integer "score_community", default: 0, null: false
    t.integer "score_docs", default: 0, null: false
    t.integer "score_reliability", default: 0, null: false
    t.boolean "anomaly", default: false, null: false
    t.string "anomaly_reason"
    t.bigint "primary_category_id"
    t.boolean "beginner_friendly", default: false, null: false
    t.string "readme_digest"
    t.datetime "synced_at"
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.datetime "summary_attempted_at"
    t.boolean "category_locked", default: false, null: false
    t.boolean "hidden", default: false, null: false
    t.string "ai_category"
    t.boolean "anomaly_override"
    t.string "category_digest"
    t.index "lower((full_name)::text)", name: "index_repositories_on_lower_full_name", unique: true
    t.index ["category_locked"], name: "index_repositories_on_category_locked", where: "category_locked"
    t.index ["description"], name: "index_repositories_on_description_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["full_name"], name: "index_repositories_on_full_name_trgm", opclass: :gin_trgm_ops, using: :gin
    t.index ["gh_created_at"], name: "index_repositories_on_gh_created_at"
    t.index ["github_id"], name: "index_repositories_on_github_id", unique: true
    t.index ["hidden"], name: "index_repositories_on_hidden", where: "hidden"
    t.index ["language"], name: "index_repositories_on_language"
    t.index ["primary_category_id", "score"], name: "index_repositories_on_primary_category_id_and_score"
    t.index ["primary_category_id"], name: "index_repositories_on_primary_category_id"
    t.index ["score", "id"], name: "index_repositories_on_score_and_id", order: :desc, where: "(archived = false)"
    t.index ["stars", "id"], name: "index_repositories_on_stars_and_id", order: :desc
    t.index ["stars_1d", "id"], name: "index_repositories_on_stars_1d_and_id", order: :desc, where: "((archived = false) AND (anomaly = false))"
    t.index ["stars_30d", "id"], name: "index_repositories_on_stars_30d_and_id", order: :desc, where: "((archived = false) AND (anomaly = false))"
    t.index ["stars_7d", "id"], name: "index_repositories_on_stars_7d_and_id", order: :desc, where: "((archived = false) AND (anomaly = false))"
    t.index ["topics"], name: "index_repositories_on_topics", using: :gin
  end

  create_table "sync_states", force: :cascade do |t|
    t.string "key", null: false
    t.jsonb "data", default: {}, null: false
    t.datetime "created_at", null: false
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_sync_states_on_key", unique: true
  end

  add_foreign_key "categories", "categories", column: "parent_id"
  add_foreign_key "category_daily_stats", "categories", on_delete: :cascade
  add_foreign_key "product_alternatives", "products", on_delete: :cascade
  add_foreign_key "product_alternatives", "repositories", on_delete: :cascade
  add_foreign_key "products", "product_groups", on_delete: :nullify
  add_foreign_key "ranking_entries", "repositories", on_delete: :cascade
  add_foreign_key "repo_categories", "categories", on_delete: :cascade
  add_foreign_key "repo_categories", "repositories", on_delete: :cascade
  add_foreign_key "repo_daily_stats", "repositories", name: "repo_daily_stats_repository_id_fkey", on_delete: :cascade
  add_foreign_key "repo_daily_stats_2026_11", "repositories", name: "repo_daily_stats_repository_id_fkey", on_delete: :cascade
  add_foreign_key "repo_daily_stats_2026_12", "repositories", name: "repo_daily_stats_repository_id_fkey", on_delete: :cascade
  add_foreign_key "repo_daily_stats_2027_01", "repositories", name: "repo_daily_stats_repository_id_fkey", on_delete: :cascade
  add_foreign_key "repo_hourly_snapshots", "repositories", on_delete: :cascade
  add_foreign_key "repo_translations", "repositories", on_delete: :cascade
  add_foreign_key "repositories", "categories", column: "primary_category_id"
end
