class WatchlistSymbolExclusion < ApplicationRecord
  belongs_to :watchlist

  validates :symbol, presence: true
  validates :symbol, uniqueness: { scope: :watchlist_id }

  before_validation :normalize_symbol

  private

  def normalize_symbol
    self.symbol = symbol.to_s.upcase.strip if symbol.present?
  end
end
