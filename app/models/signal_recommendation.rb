class SignalRecommendation < ApplicationRecord
  STRATEGY_TYPES = %w[breakout_trade trend_compounder dividend_compounder theme_watchlist].freeze
  # Derived reporting groups keep strategy_type intact while giving the app
  # a smaller surface for dashboards, filters, and Chloe summaries.
  STRATEGY_GROUPS = {
    "trade_setup" => %w[breakout_trade],
    "compounder" => %w[trend_compounder dividend_compounder theme_watchlist]
  }.freeze
  THEMES = %w[
    power_demand
    grid_infrastructure
    utility_scale_energy
    asset_ownership
    storage
    nuclear
    robotics_watchlist
    general
  ].freeze
  SUB_THEMES = %w[
    transmission
    utility
    solar
    storage
    nuclear
    nuclear_fuel
    electrification
    data_center_power
    robotics
    software
    infrastructure
    unknown
  ].freeze
  SOURCES = %w[ChartingLens Chloe Manual ThemeWatch].freeze

  has_one :trade, dependent: :destroy
  has_many :price_snapshots, dependent: :destroy
  has_many :signal_analyses, dependent: :destroy
  has_many :watchlist_memberships, dependent: :destroy
  has_many :watchlists, through: :watchlist_memberships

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
  validates :strategy_type, inclusion: { in: STRATEGY_TYPES }, allow_nil: true
  validates :theme, inclusion: { in: THEMES }, allow_nil: true
  validates :sub_theme, inclusion: { in: SUB_THEMES }, allow_nil: true
  validates :asset_intensity_score, inclusion: { in: 0..3 }, allow_nil: true
  validates :dividend_growth_years, numericality: { greater_than_or_equal_to: 0, only_integer: true }, allow_nil: true
  validates :dividend_yield, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :dividend_growth_rate, numericality: { greater_than_or_equal_to: 0 }, allow_nil: true
  validates :payout_ratio, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: 100 }, allow_nil: true
  validates :price_return_1y, :price_return_3y, :total_return_1y, :total_return_3y, numericality: true, allow_nil: true

  before_validation :normalize_symbol
  before_validation :apply_defaults
  after_commit :ensure_charting_lens_watchlist_membership, on: :create

  scope :active, -> { where.not(status: [:closed, :expired]) }
  scope :tracked, -> {
    where(status: [:new, :watching, :acted_on])
    .or(where(id: Trade.state_open.joins(:signal_recommendation).select(:signal_recommendation_id)))
  }
  scope :with_open_trade, -> { joins(:trade).merge(Trade.state_open) }
  scope :for_recommendation_date, ->(date) { where(recommendation_date: date) }
  scope :by_strategy_group, ->(group) {
    types = strategy_types_for_group(group)
    types.present? ? where(strategy_type: types) : none
  }
  scope :watchlisted, -> { joins(:watchlists).merge(Watchlist.active).distinct }

  def self.strategy_group_for(strategy_type)
    normalized = strategy_type.to_s
    STRATEGY_GROUPS.each do |group, strategy_types|
      return group if strategy_types.include?(normalized)
    end

    nil
  end

  def self.strategy_types_for_group(group)
    STRATEGY_GROUPS[group.to_s]
  end

  def latest_analysis_for(date = Date.current)
    signal_analyses.for_date(date).order(updated_at: :desc).first
  end

  def paper_return_pct
    return nil unless chartinglens_entry_price.present? && last_price.present?
    ((last_price - chartinglens_entry_price) / chartinglens_entry_price) * 100
  end

  def not_acted_on?
    trade.blank? && (decision.blank? || watch_decision? || skip_decision? || !acted_on_status?)
  end

  def entry_reference_price
    chartinglens_entry_price.presence || first_tracked_price
  end

  def tracked_entry_price
    chartinglens_entry_price.presence
  end

  def current_return_pct
    return nil unless entry_reference_price.present? && last_price.present? && entry_reference_price.to_d.nonzero?

    ((last_price.to_d - entry_reference_price.to_d) / entry_reference_price.to_d) * 100
  end

  def max_gain_seen_pct(window_days: nil)
    baseline = tracked_entry_price
    return nil unless baseline.present? && baseline.to_d.nonzero?

    high_price = highest_tracked_price(window_days: window_days)
    return nil unless high_price.present?

    ((high_price.to_d - baseline.to_d) / baseline.to_d) * 100
  end

  def max_drawdown_seen_pct(window_days: nil)
    baseline = tracked_entry_price
    return nil unless baseline.present? && baseline.to_d.nonzero?

    low_price = lowest_tracked_price(window_days: window_days)
    return nil unless low_price.present?

    ((low_price.to_d - baseline.to_d) / baseline.to_d) * 100
  end

  def days_tracked
    return nil if recommendation_date.blank?

    (Date.current - recommendation_date).to_i
  end

  def needs_decision?
    decision.blank?
  end

  def breakout_trade?
    strategy_type == "breakout_trade"
  end

  def trend_compounder?
    strategy_type == "trend_compounder"
  end

  def dividend_compounder?
    strategy_type == "dividend_compounder"
  end

  def theme_watchlist?
    strategy_type == "theme_watchlist"
  end

  def strategy_group
    self.class.strategy_group_for(strategy_type)
  end

  private

  def first_tracked_price
    price_snapshots.order(snapshot_at: :asc).pick(:price)
  end

  def highest_tracked_price(window_days: nil)
    scoped_snapshots_for(window_days: window_days).maximum(:price) || last_price
  end

  def lowest_tracked_price(window_days: nil)
    scoped_snapshots_for(window_days: window_days).minimum(:price) || last_price
  end

  def scoped_snapshots_for(window_days: nil)
    scope = price_snapshots.where("snapshot_at >= ?", recommendation_date.beginning_of_day)
    return scope if window_days.blank?

    scope.where("snapshot_at <= ?", recommendation_date.end_of_day + window_days.to_i.days)
  end

  def normalize_symbol
    self.symbol = symbol&.upcase if symbol.present?
  end

  def apply_defaults
    self.strategy_type = "breakout_trade" if strategy_type.blank?
    self.theme = "general" if theme.blank?
    self.sub_theme = "unknown" if sub_theme.blank?
    self.source = "ChartingLens" if source.blank?
  end

  def ensure_charting_lens_watchlist_membership
    return unless source == "ChartingLens"

    watchlist = Watchlist.charting_lens_watchlist!
    return if watchlist.auto_add_excluded?(symbol)

    WatchlistMembership.find_or_create_by!(watchlist: watchlist, signal_recommendation: self)
  end
end
