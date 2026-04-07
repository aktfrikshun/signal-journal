require "test_helper"

class Review::SystemTuningSuggesterTest < ActiveSupport::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
    @sequence = 0
  end

  def create_recommendation(symbol:, recommendation_date:, source: "ChartingLens", strategy_type: "breakout_trade", theme: "general", decision: "watch", win_rate: 55, entry_price: 100, last_price: 108)
    SignalRecommendation.create!(
      symbol: symbol,
      source: source,
      strategy_type: strategy_type,
      theme: theme,
      recommendation_date: recommendation_date,
      status: "watching",
      decision: decision,
      entry_score: 80,
      win_rate: win_rate,
      chartinglens_entry_price: entry_price,
      target_price: entry_price + 20,
      stop_loss_price: entry_price - 8,
      last_price: last_price,
      latest_price_at: Time.current
    )
  end

  def create_analysis(signal_recommendation:, analysis_date:, recommendation: "watch", deterministic_score: 58, momentum_score: 18, breakout_score: 12, reward_risk_ratio: 1.9, starter_candidate: false, pre_breakout_score: nil, data_incomplete: false, quote_quality: "ok")
    SignalAnalysis.create!(
      signal_recommendation: signal_recommendation,
      analysis_date: analysis_date,
      source: "rules",
      recommendation: recommendation,
      confidence: "medium",
      strategy_type: signal_recommendation.strategy_type,
      theme: signal_recommendation.theme,
      deterministic_score: deterministic_score,
      ranking_score: deterministic_score,
      momentum_score: momentum_score,
      breakout_score: breakout_score,
      starter_candidate: starter_candidate,
      pre_breakout_score: pre_breakout_score,
      reward_risk_ratio: reward_risk_ratio,
      summary: "Watch for confirmation",
      good_reasons: ["Solid setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Watch resistance"].to_json,
      metadata: {
        quote_quality: quote_quality,
        missing_fields: data_incomplete ? ["target"] : []
      }.to_json
    )
  end

  def add_winner_snapshot(recommendation, price:, snapshot_at: 2.days.ago)
    PriceSnapshot.create!(
      signal_recommendation: recommendation,
      symbol: recommendation.symbol,
      snapshot_at: snapshot_at,
      price: price
    )
  end

  def suggestion_by_type(result, suggestion_type)
    result[:suggestions].find { |suggestion| suggestion[:suggestion_type] == suggestion_type }
  end

  test "starter threshold suggestion appears when early moves cluster in strong watch zone" do
    3.times do |index|
      recommendation = create_recommendation(
        symbol: "EAR#{index}",
        recommendation_date: 8.days.ago.to_date,
        win_rate: 58
      )
      create_analysis(
        signal_recommendation: recommendation,
        analysis_date: recommendation.recommendation_date,
        deterministic_score: 52,
        momentum_score: 29,
        breakout_score: 9,
        reward_risk_ratio: 1.9,
        starter_candidate: false
      )
      add_winner_snapshot(recommendation, price: 116, snapshot_at: 4.days.ago)
    end

    result = Review::SystemTuningSuggester.call(days: 14)
    suggestion = suggestion_by_type(result, "starter_candidate_threshold")

    assert suggestion.present?
    assert_equal "medium", suggestion[:confidence]
    assert_match "50 instead of 55", suggestion[:suggested_change]
  end

  test "low win-rate suppression suggestion appears when weak-edge watch names dominate" do
    4.times do |index|
      recommendation = create_recommendation(
        symbol: "LOW#{index}",
        recommendation_date: 6.days.ago.to_date,
        win_rate: 34,
        last_price: 101
      )
      create_analysis(
        signal_recommendation: recommendation,
        analysis_date: recommendation.recommendation_date,
        deterministic_score: 46,
        momentum_score: 10,
        breakout_score: 8,
        reward_risk_ratio: 1.4
      )
      add_winner_snapshot(recommendation, price: 102, snapshot_at: 3.days.ago)
    end

    result = Review::SystemTuningSuggester.call(days: 14)
    suggestion = suggestion_by_type(result, "low_win_rate_watch_suppression")

    assert suggestion.present?
    assert_match "win_rate < 40", suggestion[:suggested_change]
  end

  test "staleness suggestion appears when old signals rarely produce quality outcomes" do
    3.times do |index|
      recommendation = create_recommendation(
        symbol: "OLD#{index}",
        recommendation_date: 25.days.ago.to_date,
        win_rate: 56,
        last_price: 101
      )
      create_analysis(
        signal_recommendation: recommendation,
        analysis_date: 2.days.ago.to_date,
        deterministic_score: 49,
        momentum_score: 11,
        breakout_score: 7,
        reward_risk_ratio: 1.5
      )
      add_winner_snapshot(recommendation, price: 101, snapshot_at: 1.day.ago)
    end

    result = Review::SystemTuningSuggester.call(days: 14)
    suggestion = suggestion_by_type(result, "staleness_penalty")

    assert suggestion.present?
    assert_match "after day 14", suggestion[:suggested_change]
  end

  test "keep current behavior suggestion appears when noise dominates missed winners" do
    3.times do |index|
      recommendation = create_recommendation(
        symbol: "NOI#{index}",
        recommendation_date: 7.days.ago.to_date,
        win_rate: 31
      )
      create_analysis(
        signal_recommendation: recommendation,
        analysis_date: recommendation.recommendation_date,
        deterministic_score: 28,
        momentum_score: 4,
        breakout_score: 3,
        reward_risk_ratio: 0.9,
        quote_quality: "fallback"
      )
      add_winner_snapshot(recommendation, price: 118, snapshot_at: 3.days.ago)
    end

    2.times do |index|
      recommendation = create_recommendation(
        symbol: "HQM#{index}",
        recommendation_date: 7.days.ago.to_date,
        win_rate: 58
      )
      create_analysis(
        signal_recommendation: recommendation,
        analysis_date: recommendation.recommendation_date,
        deterministic_score: 60,
        momentum_score: 18,
        breakout_score: 18,
        reward_risk_ratio: 2.0
      )
      add_winner_snapshot(recommendation, price: 117, snapshot_at: 3.days.ago)
    end

    result = Review::SystemTuningSuggester.call(days: 14)
    suggestion = suggestion_by_type(result, "noise_filter_reinforcement")

    assert suggestion.present?
    assert_equal true, suggestion[:keep_current]
    assert_match "Keep current low-quality suppression behavior", suggestion[:suggested_change]
  end

  test "confidence levels rise with larger and more consistent samples" do
    6.times do |index|
      recommendation = create_recommendation(
        symbol: "SRT#{index}",
        recommendation_date: 8.days.ago.to_date,
        win_rate: 60
      )
      create_analysis(
        signal_recommendation: recommendation,
        analysis_date: recommendation.recommendation_date,
        deterministic_score: 53,
        momentum_score: 31,
        breakout_score: 9,
        reward_risk_ratio: 1.8
      )
      add_winner_snapshot(recommendation, price: 118, snapshot_at: 4.days.ago)
    end

    result = Review::SystemTuningSuggester.call(days: 14)
    suggestion = suggestion_by_type(result, "starter_candidate_threshold")

    assert suggestion.present?
    assert_equal "high", suggestion[:confidence]
  end
end
