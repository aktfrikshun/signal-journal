require "test_helper"

class Review::MissedWinnerClassifierTest < ActiveSupport::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
    @sequence = 0
  end

  def create_recommendation(attributes = {})
    @sequence += 1
    SignalRecommendation.create!(
      {
        symbol: "MISS#{@sequence}",
        source: "ChartingLens",
        recommendation_date: 10.days.ago.to_date,
        status: "watching",
        decision: "watch",
        chartinglens_entry_price: 100,
        last_price: 108,
        latest_price_at: Time.current
      }.merge(attributes)
    )
  end

  def create_analysis(signal_recommendation:, **attributes)
    SignalAnalysis.create!(
      {
        signal_recommendation: signal_recommendation,
        analysis_date: signal_recommendation.recommendation_date,
        source: "rules",
        recommendation: "watch",
        confidence: "medium",
        deterministic_score: 60,
        ranking_score: 60,
        momentum_score: 18,
        breakout_score: 17,
        pre_breakout_score: 0,
        reward_risk_ratio: 2.0,
        starter_candidate: false,
        summary: "Watch for confirmation.",
        good_reasons: ["Solid setup"].to_json,
        bad_reasons: ["Needs patience"].to_json,
        what_to_watch: ["Watch resistance"].to_json,
        metadata: { quote_quality: "ok" }.to_json
      }.merge(attributes)
    )
  end

  test "returns high_quality_miss for a strong watch candidate that later ran" do
    rec = create_recommendation
    create_analysis(signal_recommendation: rec, deterministic_score: 62, momentum_score: 18, breakout_score: 18, reward_risk_ratio: 2.1)
    PriceSnapshot.create!(signal_recommendation: rec, symbol: rec.symbol, snapshot_at: 5.days.ago, price: 118)

    result = Review::MissedWinnerClassifier.call(signal_recommendation: rec, window_days: 14)

    assert_equal "high_quality_miss", result[:classification]
    assert_includes result[:classification_reasons], "Deterministic score was strong at decision time"
  end

  test "returns early_move for a winner that lacked confirmation" do
    rec = create_recommendation(symbol: "EARLY1")
    create_analysis(signal_recommendation: rec, deterministic_score: 47, momentum_score: 8, breakout_score: 6, reward_risk_ratio: 1.7)
    PriceSnapshot.create!(signal_recommendation: rec, symbol: rec.symbol, snapshot_at: 3.days.ago, price: 114)

    result = Review::MissedWinnerClassifier.call(signal_recommendation: rec, window_days: 14)

    assert_equal "early_move", result[:classification]
    assert_includes result[:classification_reasons], "Breakout confirmation had not yet triggered"
  end

  test "returns noise for a low-quality setup that later spiked" do
    rec = create_recommendation(symbol: "NOISE1")
    create_analysis(
      signal_recommendation: rec,
      deterministic_score: 28,
      momentum_score: 4,
      breakout_score: 3,
      reward_risk_ratio: 0.8,
      metadata: { quote_quality: "fallback", missing_fields: ["target"] }.to_json
    )
    PriceSnapshot.create!(signal_recommendation: rec, symbol: rec.symbol, snapshot_at: 2.days.ago, price: 120)

    result = Review::MissedWinnerClassifier.call(signal_recommendation: rec, window_days: 14)

    assert_equal "noise", result[:classification]
    assert_includes result[:classification_reasons], "Quote quality was suspect"
  end

  test "starter candidate evidence strengthens a high quality miss" do
    rec = create_recommendation(symbol: "START1")
    create_analysis(
      signal_recommendation: rec,
      deterministic_score: 57,
      momentum_score: 12,
      breakout_score: 11,
      pre_breakout_score: 52,
      starter_candidate: true,
      reward_risk_ratio: 1.9
    )
    PriceSnapshot.create!(signal_recommendation: rec, symbol: rec.symbol, snapshot_at: 4.days.ago, price: 117)

    result = Review::MissedWinnerClassifier.call(signal_recommendation: rec, window_days: 14)

    assert_equal "high_quality_miss", result[:classification]
    assert_includes result[:classification_reasons], "It was already flagged as a starter candidate"
    assert_equal true, result[:metrics][:starter_candidate]
  end
end
