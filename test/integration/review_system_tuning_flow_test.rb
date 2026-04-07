require "test_helper"

class ReviewSystemTuningFlowTest < ActionDispatch::IntegrationTest
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all

    3.times do |index|
      recommendation = SignalRecommendation.create!(
        symbol: "EAR#{index}",
        source: "ChartingLens",
        strategy_type: "breakout_trade",
        theme: "general",
        recommendation_date: 8.days.ago.to_date,
        status: "watching",
        decision: "watch",
        entry_score: 80,
        win_rate: 58,
        chartinglens_entry_price: 100,
        target_price: 120,
        stop_loss_price: 92,
        last_price: 108,
        latest_price_at: Time.current
      )

      SignalAnalysis.create!(
        signal_recommendation: recommendation,
        analysis_date: recommendation.recommendation_date,
        source: "rules",
        recommendation: "watch",
        confidence: "medium",
        deterministic_score: 52,
        ranking_score: 52,
        momentum_score: 28,
        breakout_score: 9,
        reward_risk_ratio: 1.8,
        summary: "Watch for confirmation",
        good_reasons: ["Solid setup"].to_json,
        bad_reasons: ["Needs confirmation"].to_json,
        what_to_watch: ["Watch resistance"].to_json,
        metadata: { quote_quality: "ok" }.to_json
      )

      PriceSnapshot.create!(
        signal_recommendation: recommendation,
        symbol: recommendation.symbol,
        snapshot_at: 3.days.ago,
        price: 117
      )
    end

    5.times do |index|
      recommendation = SignalRecommendation.create!(
        symbol: "NOI#{index}",
        source: "ChartingLens",
        strategy_type: "breakout_trade",
        theme: "general",
        recommendation_date: 7.days.ago.to_date,
        status: "watching",
        decision: "watch",
        entry_score: 65,
        win_rate: 31,
        chartinglens_entry_price: 100,
        target_price: 112,
        stop_loss_price: 95,
        last_price: 101,
        latest_price_at: Time.current
      )

      SignalAnalysis.create!(
        signal_recommendation: recommendation,
        analysis_date: recommendation.recommendation_date,
        source: "rules",
        recommendation: "watch",
        confidence: "low",
        deterministic_score: 28,
        ranking_score: 28,
        momentum_score: 4,
        breakout_score: 3,
        reward_risk_ratio: 0.9,
        summary: "Weak setup",
        good_reasons: [].to_json,
        bad_reasons: ["Fallback quote"].to_json,
        what_to_watch: ["Do not chase"].to_json,
        metadata: { quote_quality: "fallback" }.to_json
      )

      PriceSnapshot.create!(
        signal_recommendation: recommendation,
        symbol: recommendation.symbol,
        snapshot_at: 2.days.ago,
        price: 118
      )
    end
  end

  test "system tuning page renders deterministic suggestions" do
    get review_system_tuning_path

    assert_response :success
    assert_match "System Tuning Suggestions", response.body
    assert_match "Starter candidate threshold may be slightly too strict", response.body
    assert_match "Continue suppressing low-quality noisy setups", response.body
    assert_match "Supporting Evidence", response.body
  end
end
