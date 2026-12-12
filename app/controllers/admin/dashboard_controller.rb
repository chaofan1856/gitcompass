module Admin
  class DashboardController < BaseController
    def index
      listed = Repository.listed
      @stats = {
        "项目总数" => Repository.count,
        "公开展示" => listed.count,
        "未分类" => listed.where(primary_category_id: nil).count,
        "手工分类（已锁定）" => Repository.where(category_locked: true).count,
        "已隐藏" => Repository.where(hidden: true).count,
        "异常标记" => Repository.where(anomaly: true).count,
        "人工改过异常判定" => Repository.where.not(anomaly_override: nil).count,
        "有 AI 介绍" => RepoTranslation.distinct.count(:repository_id),
        "人工改过的介绍" => RepoTranslation.where(reviewed: true).distinct.count(:repository_id),
        "分类（大类 / 子类）" => "#{Category.where(parent_id: nil).count} / #{Category.where.not(parent_id: nil).count}",
        "后台改过的分类" => Category.where(manually_edited: true).count
      }
      @last_sync = Repository.maximum(:synced_at)
      @data_version = Pipeline::CacheVersion.current
    end

    def recompute
      recompute_later!
      redirect_to admin_root_path, notice: "已加入队列：重新分类、评分、榜单和统计会在 1–2 分钟内完成（需要 bin/jobs 在运行）。", status: :see_other
    end
  end
end
