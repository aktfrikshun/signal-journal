class SignalAlert < ApplicationRecord
  ALERT_TYPES = %w[
    breakout_confirmed
    starter_candidate_detected
    breakout_failed
    new_trend_leader
    dividend_leader_detected
    pullback_to_optimal_entry
    compounder_degrading
    entered_elite_tier
    dropped_from_elite
    large_score_increase
    large_score_decrease
    became_late_entry
    reward_risk_deterioration
    confidence_drop
    data_quality_issue
    support_violation
    rapid_momentum_shift
    sub_theme_strengthening
    new_theme_cluster
    theme_rotation
  ].freeze

  CATEGORIES = %w[trade_setup compounder ranking risk theme].freeze
  SEVERITIES = %w[low medium high].freeze

  belongs_to :signal_analysis
  belongs_to :previous_signal_analysis, class_name: "SignalAnalysis", optional: true

  validates :alert_type, presence: true, inclusion: { in: ALERT_TYPES }
  validates :category, presence: true, inclusion: { in: CATEGORIES }
  validates :message, presence: true
  validates :severity, presence: true, inclusion: { in: SEVERITIES }
  validates :triggered_at, presence: true

  scope :recent, -> { order(triggered_at: :desc, created_at: :desc) }
  scope :active, -> { where(acknowledged_at: nil, dismissed_at: nil) }
  scope :within_hours, ->(hours) { where("triggered_at >= ?", hours.to_i.hours.ago) }

  def metadata_json
    JSON.parse(metadata.presence || "{}")
  rescue JSON::ParserError
    {}
  end

  def acknowledged?
    acknowledged_at.present?
  end

  def dismissed?
    dismissed_at.present?
  end

  def subject_label
    return symbol if symbol.present?

    metadata_json["theme"].presence || metadata_json["sub_theme"].presence || "System"
  end
end
