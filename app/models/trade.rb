class Trade < ApplicationRecord
  belongs_to :signal_recommendation
  has_many :trade_fills, dependent: :destroy

  enum :state, {
    open: "open",
    partially_closed: "partially_closed",
    closed: "closed"
  }, prefix: true

  validates :signal_recommendation, presence: true
  validates :state, presence: true, inclusion: { in: states.keys }

  def unrealized_result_pct
    return nil unless entry_price.present? && signal_recommendation&.last_price.present?
    ((signal_recommendation.last_price - entry_price) / entry_price) * 100
  end
end
