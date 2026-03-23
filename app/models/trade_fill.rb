class TradeFill < ApplicationRecord
  belongs_to :trade

  enum :fill_type, {
    buy: "buy",
    sell: "sell"
  }, prefix: true

  validates :fill_type, presence: true, inclusion: { in: fill_types.keys }
  validates :quantity, presence: true
  validates :price, presence: true
end
