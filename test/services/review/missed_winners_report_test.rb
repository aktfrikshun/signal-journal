require "test_helper"

class Review::MissedWinnersReportTest < ActiveSupport::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  def create_candidate(symbol:, recommendation_date:, strategy_type: "breakout_trade", theme: "general", source: "ChartingLens", traded: false, starter_candidate: false, pre_breakout_score: nil)
    recommendation = SignalRecommendation.create!(
      symbol: symbol,
      source: source,
      strategy_type: strategy_type,
      theme: theme,
      recommendation_date: recommendation_date,
      status: "watching",
      decision: "watch",
      chartinglens_entry_price: 100,
      last_price: 108,
      latest_price_at: Time.current
    )

    SignalAnalysis.create!(
      signal_recommendation: recommendation,
      analysis_date: recommendation_date,
      source: "rules",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 58,
      ranking_score: 58,
      momentum_score: 14,
      breakout_score: 12,
      starter_candidate: starter_candidate,
      pre_breakout_score: pre_breakout_score,
      reward_risk_ratio: 1.9,
      summary: "Watch for confirmation",
      good_reasons: ["Solid setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Watch resistance"].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    PriceSnapshot.create!(
      signal_recommendation: recommendation,
      symbol: recommendation.symbol,
      snapshot_at: recommendation_date + 3.days,
      price: 112
    )

    if traded
      Trade.create!(signal_recommendation: recommendation, entry_price: 100, state: "open")
    end

    recommendation
  end

  test "excludes acted-on recommendations" do
    create_candidate(symbol: "PWR", recommendation_date: 10.days.ago.to_date, traded: true)
    candidate = create_candidate(symbol: "ETN", recommendation_date: 10.days.ago.to_date)

    report = Review::MissedWinnersReport.call(days: 14)

    assert_equal ["ETN"], report[:rows].map { |row| row[:symbol] }
  end

  test "respects the review window" do
    create_candidate(symbol: "OLD1", recommendation_date: 25.days.ago.to_date)
    create_candidate(symbol: "NEW1", recommendation_date: 5.days.ago.to_date)

    report = Review::MissedWinnersReport.call(days: 14)

    assert_equal ["NEW1"], report[:rows].map { |row| row[:symbol] }
  end

  test "respects strategy and theme filters" do
    create_candidate(symbol: "PWR", recommendation_date: 5.days.ago.to_date, strategy_type: "trend_compounder", theme: "grid_infrastructure", source: "ThemeWatch")
    create_candidate(symbol: "NVDA", recommendation_date: 5.days.ago.to_date, strategy_type: "breakout_trade", theme: "general")

    report = Review::MissedWinnersReport.call(days: 14, strategy_type: "trend_compounder", theme: "grid_infrastructure", source: "ThemeWatch")

    assert_equal ["PWR"], report[:rows].map { |row| row[:symbol] }
  end

  test "includes starter candidate evidence in report rows" do
    create_candidate(
      symbol: "CRWV",
      recommendation_date: 5.days.ago.to_date,
      starter_candidate: true,
      pre_breakout_score: 56
    )

    report = Review::MissedWinnersReport.call(days: 14)
    row = report[:rows].first

    assert_equal "CRWV", row[:symbol]
    assert_equal true, row[:starter_candidate]
    assert_equal 56.0, row[:pre_breakout_score]
  end
end
