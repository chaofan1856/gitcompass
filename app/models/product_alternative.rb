class ProductAlternative < ApplicationRecord
  belongs_to :product
  belongs_to :repository
end
