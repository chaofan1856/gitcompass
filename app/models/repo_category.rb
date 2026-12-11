class RepoCategory < ApplicationRecord
  belongs_to :repository
  belongs_to :category
end
