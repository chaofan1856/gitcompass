class CategoryDailyStat < ApplicationRecord
  self.primary_key = [:category_id, :day]
  belongs_to :category
end
