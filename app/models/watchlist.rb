class Watchlist < ApplicationRecord
  STRATEGY_MODES = %w[trade_setup compounder mixed].freeze
  CHARTING_LENS_NAME = "ChartingLens".freeze

  has_many :watchlist_memberships, dependent: :destroy
  has_many :watchlist_symbol_exclusions, dependent: :destroy
  has_many :signal_recommendations, -> { distinct.order(:symbol) }, through: :watchlist_memberships

  validates :name, presence: true
  validates :strategy_mode, inclusion: { in: STRATEGY_MODES }, allow_blank: true
  validates :theme, inclusion: { in: SignalRecommendation::THEMES }, allow_blank: true

  scope :active, -> { where(active: true) }
  scope :ordered, -> { order(active: :desc, name: :asc) }

  def self.charting_lens_watchlist!
    watchlist = find_or_initialize_by(name: CHARTING_LENS_NAME)
    watchlist.description = "System-managed watchlist for imported ChartingLens signals."
    watchlist.active = true
    watchlist.strategy_mode = "trade_setup" if watchlist.strategy_mode.blank?
    watchlist.system_managed = true
    watchlist.save! if watchlist.new_record? || watchlist.changed?
    watchlist
  end

  def self.active_signal_ids
    active.joins(:watchlist_memberships).distinct.pluck("watchlist_memberships.signal_recommendation_id")
  end

  def signals_scope
    SignalRecommendation.where(id: watchlist_memberships.select(:signal_recommendation_id))
  end

  def analyses_scope(date: nil)
    scope = SignalAnalysis.where(signal_recommendation_id: signals_scope.select(:id))
    date.present? ? scope.for_date(date) : scope
  end

  def default_strategy_type
    case strategy_mode
    when "compounder"
      "trend_compounder"
    else
      "breakout_trade"
    end
  end

  def protected_from_deletion?
    system_managed?
  end

  def auto_add_excluded?(symbol)
    watchlist_symbol_exclusions.exists?(symbol: symbol.to_s.upcase.strip)
  end
end
