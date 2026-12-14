module Admin
  class RepositoriesController < BaseController
    PER_PAGE = 50
    FILTERS = {
      "uncategorized" => "未分类", "locked" => "手工分类", "hidden" => "已隐藏",
      "anomaly" => "异常标记", "edited" => "人工改过介绍", "no_summary" => "没有 AI 介绍"
    }.freeze

    before_action :set_repo, except: %i[index create]

    def index
      @q = params[:q].to_s.strip
      @filter = params[:filter].presence_in(FILTERS.keys)
      @category = Category.find_by(slug: params[:cat]) if params[:cat].present?
      scope = Repository.all
      scope = scope.where("full_name ILIKE ?", "%#{Repository.sanitize_sql_like(@q)}%") if @q.present?
      scope = scope.in_categories(@category.subtree_ids) if @category
      scope = case @filter
              when "uncategorized" then scope.where(primary_category_id: nil)
              when "locked" then scope.where(category_locked: true)
              when "hidden" then scope.where(hidden: true)
              when "anomaly" then scope.where(anomaly: true)
              when "edited" then scope.where(id: RepoTranslation.where(reviewed: true).select(:repository_id))
              when "no_summary" then scope.where.not(id: RepoTranslation.select(:repository_id))
              else scope
              end
      @total = scope.count
      @page = [params[:page].to_i, 1].max
      @repos = scope.includes(:primary_category).order(stars: :desc, id: :desc).offset((@page - 1) * PER_PAGE).limit(PER_PAGE)
    end

    # Add a project GitHub discovery has not picked up (or refresh one) by owner/name or URL.
    def create
      name = params[:full_name].to_s.strip.sub(%r{\Ahttps?://(www\.)?github\.com/}i, "").delete_suffix(".git")
      name = name.split(%r{[/?#]}).first(2).join("/")
      unless name.match?(%r{\A[\w.-]+/[\w.-]+\z})
        redirect_to admin_repositories_path, alert: "请输入 owner/repo 或 GitHub 链接。", status: :see_other
        return
      end
      repo = Github::Discovery.new.import(name)
      if repo
        Pipeline::Categorizer.new.run(Repository.where(id: repo.id))
        recompute_later!
        redirect_to edit_admin_repository_path(repo), notice: "已添加 #{repo.full_name}，评分和榜单会在重新计算后更新。", status: :see_other
      else
        redirect_to admin_repositories_path, alert: "GitHub 上找不到 #{name}（或接口暂时不可用）。", status: :see_other
      end
    end

    def edit
      @translations = @repo.translations.index_by(&:locale)
      @categories = Category.roots.includes(:children).to_a
      @linked = @repo.repo_categories.pluck(:category_id)
    end

    # Visibility and the spam-flag decision.
    def update
      p = params.require(:repository)
      override = { "true" => true, "false" => false }[p[:anomaly_override].to_s]
      changed_flag = override != @repo.anomaly_override
      @repo.update!(hidden: p[:hidden] == "1", anomaly_override: override)
      @repo.update_columns(anomaly: override, anomaly_reason: ("manual" if override)) unless override.nil?
      Pipeline::CategoryStats.new.run
      recompute_later! if changed_flag
      refresh_public_pages!
      redirect_to edit_admin_repository_path(@repo), notice: "已保存。", status: :see_other
    end

    # Hand-picked categories: the project is locked so the hourly run leaves it alone.
    def categories
      primary = Category.find_by(id: params[:primary_category_id])
      unless primary
        redirect_to edit_admin_repository_path(@repo), alert: "请选择主分类。", status: :see_other
        return
      end
      extra = Category.where(id: Array(params[:category_ids])).to_a
      ids = ([primary.parent_id, primary.id] + extra.flat_map { [_1.parent_id, _1.id] }).compact.uniq
      Repository.transaction do
        @repo.repo_categories.delete_all
        RepoCategory.insert_all(ids.map { { repository_id: @repo.id, category_id: _1, primary: _1 == primary.id } })
        @repo.update!(primary_category_id: primary.id, category_locked: true)
      end
      Pipeline::CategoryStats.new.run
      refresh_public_pages!
      redirect_to edit_admin_repository_path(@repo), notice: "分类已保存并锁定（自动分类不会再改动它）。", status: :see_other
    end

    def unlock
      @repo.update!(category_locked: false)
      Pipeline::Categorizer.new.run(Repository.where(id: @repo.id), force: true)
      Pipeline::CategoryStats.new.run
      refresh_public_pages!
      redirect_to edit_admin_repository_path(@repo), notice: "已恢复自动分类。", status: :see_other
    end

    # Edited descriptions are marked reviewed, and the AI never overwrites them.
    def translations
      now = Time.current
      difficulty = params[:difficulty].presence_in(RepoTranslation::DIFFICULTIES)
      existing = @repo.translations.index_by(&:locale)
      rows = SiteLocales::ALL.filter_map do |loc|
        f = params.dig(:t, loc) or next
        tagline, what, audience = f[:tagline].to_s.strip, f[:what].to_s.strip, f[:audience].to_s.strip
        old = existing[loc]
        next if tagline.empty? && old.nil?
        same = old && old.tagline.to_s == tagline && old.what.to_s == what && old.audience.to_s == audience &&
               (difficulty.nil? || old.difficulty == difficulty)
        next if same
        { repository_id: @repo.id, locale: loc, tagline: tagline.first(300), what: what.first(1200), audience: audience.first(600),
          difficulty: difficulty || old&.difficulty, reviewed: true, source_digest: old&.source_digest || "manual",
          created_at: old&.created_at || now, updated_at: now }
      end
      if rows.any?
        RepoTranslation.upsert_all(rows, unique_by: %i[repository_id locale], record_timestamps: false,
                                   update_only: %i[tagline what audience difficulty reviewed updated_at])
        @repo.touch
        refresh_public_pages!
      end
      redirect_to edit_admin_repository_path(@repo, anchor: "intro"),
                  notice: rows.any? ? "已保存 #{rows.size} 种语言的介绍（AI 不会覆盖）。" : "没有改动。", status: :see_other
    end

    # Hand the description back to the AI: it is rewritten on the next summary run.
    def reset_translations
      @repo.translations.update_all(reviewed: false)
      @repo.update_columns(readme_digest: nil, summary_attempted_at: nil)
      redirect_to edit_admin_repository_path(@repo, anchor: "intro"), notice: "已交还给 AI，下次生成介绍时会重写（需要配置 Anthropic API）。", status: :see_other
    end

    private

    def set_repo
      @repo = Repository.find_by(full_name: params[:id]) || Repository.find(params[:id])
    end
  end
end
