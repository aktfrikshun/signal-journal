require "test_helper"

class Dashboard::OverviewQueryTest < ActiveSupport::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
    @sequence = 0
  end

  def create_analysis(symbol:, strategy_type:, recommendation:, ranking_score:, theme: "general", source: "ChartingLens", analysis_date: Date.current)
    @sequence += 1
    signal = SignalRecommendation.create!(
      symbol: symbol,
      source: source,
      recommendation_date: analysis_date,
      status: "new",
      strategy_type: strategy_type,
      theme: theme,
      last_price: 100 + @sequence,
      latest_price_at: Time.current
    )

    SignalAnalysis.create!(
      signal_recommendation: signal,
      analysis_date: analysis_date,
      source: "rules",
      strategy_type: strategy_type,
      theme: theme,
      recommendation: recommendation,
      confidence: "high",
      deterministic_score: ranking_score,
      ranking_score: ranking_score,
      entry_timing: "optimal",
      starter_candidate: false,
      buy_now_eligible: recommendation == "buy_now",
      summary: "#{symbol} summary",
      good_reasons: ["strong"].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
  end

  test "builds dashboard sections from persisted analyses" do
    create_analysis(symbol: "EXE", strategy_type: "breakout_trade", recommendation: "buy_now", ranking_score: 82)
    create_analysis(symbol: "PWR", strategy_type: "trend_compounder", recommendation: "watch", ranking_score: 74, theme: "grid_infrastructure", source: "ThemeWatch")

    result = Dashboard::OverviewQuery.call(filters: {})

    assert_equal 2, result.total_signals
    assert_equal ["EXE"], result.tactical_trade_setups.map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["PWR"], result.compounder_leaders.map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["EXE", "PWR"], result.top_opportunities.map { |row| row[:symbol] }
    assert_equal "grid_infrastructure", result.theme_leadership.first[:theme]
  end

  test "applies dashboard filters server side" do
    create_analysis(symbol: "EXE", strategy_type: "breakout_trade", recommendation: "buy_now", ranking_score: 82)
    create_analysis(symbol: "NEE", strategy_type: "dividend_compounder", recommendation: "watch", ranking_score: 76, theme: "utility_scale_energy", source: "Manual")

    result = Dashboard::OverviewQuery.call(filters: { strategy_group: "compounder", source: "Manual" })

    assert_equal 1, result.total_signals
    assert_equal ["NEE"], result.full_signal_rows.map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["NEE"], result.compounder_leaders.map { |analysis| analysis.signal_recommendation.symbol }
    assert_empty result.tactical_trade_setups
  end
end
