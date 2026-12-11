# Last 30 daily star counts for many repositories in one query (for list rows).
module Sparklines
  def self.for(ids, days: 30)
    return {} if ids.empty?
    RepoDailyStat.where(repository_id: ids, day: days.days.ago.to_date..)
                 .order(:day).pluck(:repository_id, :stars)
                 .group_by(&:first).transform_values { |rows| rows.map(&:last) }
  end
end
