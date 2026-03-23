class SignalAnalysis < ApplicationRecord
  SOURCES = %w[rules ai rules+ai].freeze

  belongs_to :signal_recommendation

  validates :signal_recommendation_id, presence: true
  validates :analysis_date, presence: true
  validates :source, presence: true, inclusion: { in: SOURCES }
  validates :recommendation, presence: true, inclusion: { in: %w[buy_now watch skip] }
  validates :confidence, presence: true, inclusion: { in: %w[high medium low] }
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
