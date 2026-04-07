require "test_helper"

class ReviewMissedWinnersFlowTest < ActionDispatch::IntegrationTest
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all

    @recommendation = SignalRecommendation.create!(
      symbol: "PWR",
      source: "ThemeWatch",
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      recommendation_date: 7.days.ago.to_date,
      status: "watching",
      decision: "watch",
      chartinglens_entry_price: 100,
      last_price: 110,
      latest_price_at: Time.current
    )

    SignalAnalysis.create!(
      signal_recommendation: @recommendation,
      analysis_date: @recommendation.recommendation_date,
      source: "rules",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 58,
      ranking_score: 58,
      momentum_score: 14,
      breakout_score: 12,
      reward_risk_ratio: 1.9,
      summary: "Watch for confirmation",
      good_reasons: ["Solid setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Watch resistance"].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    PriceSnapshot.create!(
      signal_recommendation: @recommendation,
      symbol: "PWR",
      snapshot_at: 2.days.ago,
      price: 118
    )
  end

  test "missed winners page renders classified rows" do
    get review_missed_winners_path

    assert_response :success
    assert_match "Missed Winners Review", response.body
    assert_match "PWR", response.body
    assert_match "Early Moves", response.body
  end
end
