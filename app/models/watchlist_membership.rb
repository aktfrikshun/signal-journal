class WatchlistMembership < ApplicationRecord
  belongs_to :watchlist
  belongs_to :signal_recommendation

  validates :watchlist_id, uniqueness: { scope: :signal_recommendation_id }
end
