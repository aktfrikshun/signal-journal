class SignalAnalysis < ApplicationRecord
  SOURCES = %w[rules ai rules+ai].freeze
  STRATEGY_TYPES = SignalRecommendation::STRATEGY_TYPES.freeze
  STRATEGY_GROUPS = SignalRecommendation::STRATEGY_GROUPS.freeze
  ENTRY_TIMINGS = %w[early optimal late].freeze

  belongs_to :signal_recommendation

  validates :signal_recommendation_id, presence: true
  validates :analysis_date, presence: true
  validates :source, presence: true, inclusion: { in: SOURCES }
  validates :recommendation, presence: true, inclusion: { in: %w[buy_now watch skip] }
  validates :confidence, presence: true, inclusion: { in: %w[high medium low] }
  validates :strategy_type, inclusion: { in: STRATEGY_TYPES }, allow_nil: true
  validates :theme, inclusion: { in: SignalRecommendation::THEMES }, allow_nil: true
  validates :entry_timing, inclusion: { in: ENTRY_TIMINGS }, allow_nil: true
  validates :signal_recommendation_id, uniqueness: { scope: [:analysis_date, :source] }

  enum :recommendation, {
    buy_now: "buy_now",
    watch: "watch",
    skip: "skip"
  }, suffix: true

  enum :confidence, {
    high: "high",
    medium: "medium",
    low: "low"
  }, suffix: true

  scope :for_date, ->(date) { where(analysis_date: date) }
  scope :by_recommendation, ->(rec) { where(recommendation: rec) }
  scope :by_entry_timing, ->(timing) { where(entry_timing: timing) }
  scope :ordered_for_surface, -> { order(ranking_score: :desc, confidence: :asc, updated_at: :desc) }
  scope :high_confidence, -> { where(confidence: "high") }
  scope :optimal_entries, -> { where(entry_timing: "optimal") }
  scope :for_theme, ->(theme) { where(theme: theme) }
  scope :for_sub_theme, ->(sub_theme) { joins(:signal_recommendation).where(signal_recommendations: { sub_theme: sub_theme }) }
  scope :by_strategy_group, ->(group) {
    types = SignalRecommendation.strategy_types_for_group(group)
    types.present? ? where(strategy_type: types) : none
  }
  scope :elite_trade_setups, -> {
    by_strategy_group("trade_setup")
      .where(recommendation: %w[buy_now watch])
      .where("ranking_score >= ?", 65)
      .ordered_for_surface
  }
  scope :elite_compounders, -> {
    by_strategy_group("compounder")
      .where(recommendation: %w[buy_now watch])
      .where("ranking_score >= ?", 65)
      .ordered_for_surface
  }

  def good_reasons_list
    parse_list(good_reasons)
  end

  def momentum_notes_list
    parse_list(momentum_notes)
  end

  def breakout_notes_list
    parse_list(breakout_notes)
  end

  def bad_reasons_list
    parse_list(bad_reasons)
  end

  def what_to_watch_list
    parse_list(what_to_watch)
  end

  def starter_candidate_reasons_list
    parse_list(starter_candidate_reasons)
  end

  def metadata_json
    parse_json(metadata, default: {})
  end

  def has_open_trade?
    metadata_json["has_open_trade"] == true
  end

  def missing_fields
    Array(metadata_json["missing_fields"])
  end

  def data_incomplete?
    missing_fields.any?
  end

  def display_recommendation
    return "starter_candidate" if starter_candidate? && watch_recommendation?

    case strategy_type
    when "trend_compounder"
      watch_recommendation? ? "accumulate" : (skip_recommendation? ? "avoid" : "watch")
    when "dividend_compounder"
      buy_now_recommendation? ? "strong_compounder" : (watch_recommendation? ? "watch" : "avoid")
    else
      recommendation
    end
  end

  def early_entry?
    entry_timing == "early"
  end

  def optimal_entry?
    entry_timing == "optimal"
  end

  def late_entry?
    entry_timing == "late"
  end

  def strategy_group
    self.class.strategy_group_for(strategy_type || signal_recommendation&.strategy_type)
  end

  def self.strategy_group_for(strategy_type)
    SignalRecommendation.strategy_group_for(strategy_type)
  end

  private

  def parse_list(value)
    return [] if value.blank?

    parsed = parse_json(value, default: nil)
    return parsed if parsed.is_a?(Array)

    value.to_s.split("\n").map(&:strip).reject(&:blank?)
  end

  def parse_json(value, default:)
    JSON.parse(value)
  rescue JSON::ParserError, TypeError
    default
  end
end
