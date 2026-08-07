class PriceSnapshot < ApplicationRecord
  belongs_to :signal_recommendation

  validates :symbol, presence: true
  validates :snapshot_at, presence: true
  validates :price, presence: true
  validates :quote_quality, inclusion: { in: %w[ok fallback stale missing suspect warning] }, allow_blank: true
end
