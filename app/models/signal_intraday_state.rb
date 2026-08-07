class SignalIntradayState < ApplicationRecord
  ENTRY_TIMINGS = SignalAnalysis::ENTRY_TIMINGS.freeze
  RECOMMENDATIONS = SignalAnalysis.recommendations.keys.freeze

  belongs_to :signal_recommendation
  belongs_to :signal_analysis

  validates :symbol, presence: true
  validates :last_checked_at, presence: true
  validates :last_entry_timing, inclusion: { in: ENTRY_TIMINGS }, allow_blank: true
  validates :last_recommendation, inclusion: { in: RECOMMENDATIONS }, allow_blank: true

  scope :recent, -> { order(last_checked_at: :desc, updated_at: :desc) }

  def metadata_json
    JSON.parse(metadata.presence || "{}")
  rescue JSON::ParserError
    {}
  end
end
