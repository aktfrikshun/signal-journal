require "test_helper"

class Dashboard::OverviewQueryTest < ActiveSupport::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
    @sequence = 0
  end

  def create_analysis(symbol:, strategy_type:, recommendation:, ranking_score:, theme: "general", sub_theme: "unknown", source: "ChartingLens", analysis_date: Date.current, confidence: "high", entry_timing: "optimal", starter_candidate: false, pre_breakout_score: nil, paper_return_pct: nil, dividend_yield: nil, total_return_1y: nil, total_return_3y: nil, compounder_score: nil, pullback_quality_score: nil)
    @sequence += 1
    signal = SignalRecommendation.create!(
      symbol: symbol,
      source: source,
      recommendation_date: analysis_date,
      status: "new",
      strategy_type: strategy_type,
      theme: theme,
      sub_theme: sub_theme,
      dividend_yield: dividend_yield,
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
      confidence: confidence,
      deterministic_score: ranking_score,
      ranking_score: ranking_score,
      entry_timing: entry_timing,
      starter_candidate: starter_candidate,
      pre_breakout_score: pre_breakout_score,
      compounder_score: compounder_score,
      pullback_quality_score: pullback_quality_score,
      dividend_yield: dividend_yield,
      total_return_1y: total_return_1y,
      total_return_3y: total_return_3y,
      paper_return_pct: paper_return_pct,
      buy_now_eligible: recommendation == "buy_now",
      summary: "#{symbol} summary",
      good_reasons: ["strong"].to_json,
      bad_reasons: ["risk"].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
  end

  test "builds dashboard sections from persisted analyses" do
    create_analysis(symbol: "EXE", strategy_type: "breakout_trade", recommendation: "buy_now", ranking_score: 82, paper_return_pct: 6.5)
    create_analysis(symbol: "PWR", strategy_type: "trend_compounder", recommendation: "watch", ranking_score: 74, theme: "grid_infrastructure", sub_theme: "transmission", source: "ThemeWatch", paper_return_pct: 4.1, total_return_1y: 18.2, total_return_3y: 46.5, compounder_score: 42, pullback_quality_score: 18)
    create_analysis(symbol: "ETN", strategy_type: "breakout_trade", recommendation: "watch", ranking_score: 72, entry_timing: "early", starter_candidate: true, pre_breakout_score: 58)

    result = Dashboard::OverviewQuery.call(filters: {})

    assert_equal 3, result.total_signals
    assert_equal ["EXE"], result.tactical_trade_setups[:confirmed_breakouts].map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["ETN"], result.tactical_trade_setups[:starter_candidates].map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["PWR"], result.compounder_leaders[:trend].map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["ETN"], result.starter_candidates.map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["EXE", "PWR"], result.top_opportunities.first(2).map { |row| row[:symbol] }
    assert_equal "grid_infrastructure", result.theme_leadership.first[:theme]
    assert_equal "transmission", result.emerging_trends[:leading_subthemes].first[:sub_theme]
    assert_equal "late_entry", Dashboard::TrapCategorizer.call(result.avoid_traps.first)[:category] if result.avoid_traps.first.present?
  end

  test "applies dashboard filters server side" do
    create_analysis(symbol: "EXE", strategy_type: "breakout_trade", recommendation: "buy_now", ranking_score: 82)
    create_analysis(symbol: "NEE", strategy_type: "dividend_compounder", recommendation: "watch", ranking_score: 76, theme: "utility_scale_energy", sub_theme: "utility", source: "Manual", dividend_yield: 2.9, total_return_1y: 15.1, total_return_3y: 44.0, compounder_score: 40, pullback_quality_score: 17)

    result = Dashboard::OverviewQuery.call(filters: { strategy_group: "compounder", source: "Manual", sub_theme: "utility", recommendation: "watch", tier: "strong" })

    assert_equal 1, result.total_signals
    assert_equal ["NEE"], result.full_signal_rows.map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["NEE"], result.compounder_leaders[:dividend].map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["NEE"], result.compounder_leaders[:pullback_ready].map { |analysis| analysis.signal_recommendation.symbol }
    assert_empty result.tactical_trade_setups[:confirmed_breakouts]
  end

  test "search and timing filters narrow starter stalking rows" do
    create_analysis(symbol: "ETN", strategy_type: "breakout_trade", recommendation: "watch", ranking_score: 73, entry_timing: "early", starter_candidate: true, pre_breakout_score: 56)
    create_analysis(symbol: "CEG", strategy_type: "trend_compounder", recommendation: "watch", ranking_score: 78, theme: "power_demand", entry_timing: "optimal")

    result = Dashboard::OverviewQuery.call(filters: { search: "etn", entry_timing: "early" })

    assert_equal ["ETN"], result.full_signal_rows.map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["ETN"], result.starter_candidates.map { |analysis| analysis.signal_recommendation.symbol }
  end
end
