class SignalRecommendation < ApplicationRecord
  has_one :trade, dependent: :destroy
  has_many :price_snapshots, dependent: :destroy
  has_many :signal_analyses, dependent: :destroy

  enum :status, {
    new: "new",
    watching: "watching",
    acted_on: "acted_on",
    skipped: "skipped",
    expired: "expired",
    closed: "closed"
  }, suffix: true

  enum :decision, {
    buy: "buy",
    watch: "watch",
    skip: "skip"
  }, suffix: true

  validates :symbol, presence: true
  validates :recommendation_date, presence: true
  validates :source, presence: true
  validates :status, presence: true
  validates :decision, inclusion: { in: decisions.keys }, allow_nil: true

  before_validation :normalize_symbol

  scope :active, -> { where.not(status: [:closed, :expired]) }
  scope :tracked, -> {
    where(status: [:new, :watching, :acted_on])
    .or(where(id: Trade.state_open.joins(:signal_recommendation).select(:signal_recommendation_id)))
  }
  scope :with_open_trade, -> { joins(:trade).merge(Trade.state_open) }
  scope :for_recommendation_date, ->(date) { where(recommendation_date: date) }

  def latest_analysis_for(date = Date.current)
    signal_analyses.for_date(date).order(updated_at: :desc).first
  end

  def paper_return_pct
    return nil unless chartinglens_entry_price.present? && last_price.present?
    ((last_price - chartinglens_entry_price) / chartinglens_entry_price) * 100
  end

  def needs_decision?
    decision.blank?
  end

  private

  def normalize_symbol
    self.symbol = symbol&.upcase if symbol.present?
  end
end
