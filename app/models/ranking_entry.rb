class RankingEntry < ApplicationRecord
  belongs_to :repository

  PERIODS = %w[day week month].freeze

  # Board keys: "<period>", "<period>:new", "<period>:cat:<slug>", "<period>:lang:<language>"
  def self.board_key(period:, new_only: false, category: nil, language: nil)
    parts = [PERIODS.include?(period) ? period : "week"]
    parts << "new" if new_only
    parts << "cat:#{category}" if category.present?
    parts << "lang:#{language.downcase}" if language.present? && category.blank?
    parts.join(":")
  end

  def self.latest_snapshot(board)
    where(board: board).maximum(:snapshot_on)
  end

  def self.board(board, limit: 50)
    day = latest_snapshot(board)
    # A board that stopped being rebuilt (category emptied, language fell out of the
    # top list) must not be shown as today's ranking.
    return none if day.nil? || day < Date.yesterday
    # Hidden in the admin since the last rebuild: drop it now rather than at the next run.
    where(board: board, snapshot_on: day).where.not(repository_id: Repository.where(hidden: true).select(:id))
      .order(:rank).limit(limit).includes(repository: :translations)
  end
end
