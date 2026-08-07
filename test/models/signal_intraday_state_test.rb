require "test_helper"

class SignalIntradayStateTest < ActiveSupport::TestCase
  test "parses metadata safely" do
    recommendation = SignalRecommendation.create!(
      symbol: "PWR",
      source: "ThemeWatch",
      recommendation_date: Date.current,
      status: "new"
    )
    analysis = SignalAnalysis.create!(
      signal_recommendation: recommendation,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "high",
      deterministic_score: 70,
      ranking_score: 70,
      summary: "Test",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: {}.to_json
    )

    state = SignalIntradayState.new(
      signal_recommendation: recommendation,
      signal_analysis: analysis,
      symbol: "PWR",
      last_checked_at: Time.current,
      metadata: { price_move_pct: 1.2 }.to_json
    )

    assert_equal 1.2, state.metadata_json["price_move_pct"]
  end
end
