require "test_helper"

class Signals::AlertGeneratorTest < ActiveSupport::TestCase
  setup do
    SignalAlert.delete_all
    SignalAnalysis.delete_all
    SignalRecommendation.delete_all
    @symbol_sequence = 0
  end

  test "emits breakout confirmed for watch to buy now transition" do
    recommendation = create_recommendation(symbol: "EXE", strategy_type: "breakout_trade")
    create_analysis(recommendation:, analysis_date: Date.yesterday, recommendation_value: "watch", confidence: "high", ranking_score: 72, entry_timing: "early")
    current = create_analysis(recommendation:, analysis_date: Date.current, recommendation_value: "buy_now", confidence: "high", ranking_score: 89, entry_timing: "optimal", buy_now_eligible: true)

    alerts = Signals::AlertGenerator.call(current_analyses: [current], triggered_at: Time.zone.parse("2026-04-08 10:00:00"))

    assert_equal ["breakout_confirmed", "entered_elite_tier", "large_score_increase"], alerts.map(&:alert_type)
    assert_equal "high", alerts.first.severity
  end

  test "emits compounder pullback alert when entry improves to optimal" do
    recommendation = create_recommendation(symbol: "NEE", strategy_type: "dividend_compounder", source: "Manual")
    create_analysis(recommendation:, analysis_date: Date.yesterday, strategy_type: "dividend_compounder", recommendation_value: "watch", confidence: "high", ranking_score: 68, entry_timing: "early", compounder_score: 36, dividend_yield: 2.8)
    current = create_analysis(recommendation:, analysis_date: Date.current, strategy_type: "dividend_compounder", recommendation_value: "watch", confidence: "high", ranking_score: 76, entry_timing: "optimal", compounder_score: 43, pullback_quality_score: 18, dividend_yield: 2.9, total_return_1y: 14.0)

    alerts = Signals::AlertGenerator.call(current_analyses: [current])

    assert_includes alerts.map(&:alert_type), "dividend_leader_detected"
    assert_includes alerts.map(&:alert_type), "pullback_to_optimal_entry"
  end

  test "emits degradation alerts when timing worsens and confidence drops" do
    recommendation = create_recommendation(symbol: "TT", strategy_type: "breakout_trade")
    create_analysis(recommendation:, analysis_date: Date.yesterday, recommendation_value: "watch", confidence: "high", ranking_score: 74, entry_timing: "optimal", reward_risk_ratio: 2.1)
    current = create_analysis(recommendation:, analysis_date: Date.current, recommendation_value: "skip", confidence: "medium", ranking_score: 58, entry_timing: "late", reward_risk_ratio: 1.5)

    alerts = Signals::AlertGenerator.call(current_analyses: [current])

    assert_includes alerts.map(&:alert_type), "became_late_entry"
    assert_includes alerts.map(&:alert_type), "reward_risk_deterioration"
    assert_includes alerts.map(&:alert_type), "confidence_drop"
  end

  test "suppresses duplicate alerts within the throttle window" do
    recommendation = create_recommendation(symbol: "PWR", strategy_type: "trend_compounder", source: "ThemeWatch")
    create_analysis(recommendation:, analysis_date: Date.yesterday, strategy_type: "trend_compounder", recommendation_value: "watch", confidence: "high", ranking_score: 62, entry_timing: "early", compounder_score: 32)
    current = create_analysis(recommendation:, analysis_date: Date.current, strategy_type: "trend_compounder", recommendation_value: "watch", confidence: "high", ranking_score: 74, entry_timing: "optimal", compounder_score: 42, pullback_quality_score: 16)

    SignalAlert.create!(
      symbol: "PWR",
      signal_analysis: current,
      previous_signal_analysis: SignalAnalysis.where(signal_recommendation: recommendation).order(:analysis_date).first,
      alert_type: "pullback_to_optimal_entry",
      category: "compounder",
      message: "Existing alert",
      severity: "medium",
      triggered_at: 2.hours.ago,
      metadata: {}.to_json
    )

    alerts = Signals::AlertGenerator.call(current_analyses: [current])

    refute_includes alerts.map(&:alert_type), "pullback_to_optimal_entry"
  end

  test "emits theme alerts when a sub theme strengthens" do
    prev_a = create_recommendation(symbol: "PWR", strategy_type: "trend_compounder", source: "ThemeWatch", theme: "grid_infrastructure", sub_theme: "transmission")
    prev_b = create_recommendation(symbol: "ETN", strategy_type: "trend_compounder", source: "ThemeWatch", theme: "grid_infrastructure", sub_theme: "electrification")
    current_c = create_recommendation(symbol: "HUBB", strategy_type: "trend_compounder", source: "ThemeWatch", theme: "grid_infrastructure", sub_theme: "transmission")
    current_d = create_recommendation(symbol: "POWL", strategy_type: "trend_compounder", source: "ThemeWatch", theme: "grid_infrastructure", sub_theme: "transmission")
    current_e = create_recommendation(symbol: "MTZ", strategy_type: "trend_compounder", source: "ThemeWatch", theme: "grid_infrastructure", sub_theme: "transmission")

    create_analysis(recommendation: prev_a, analysis_date: Date.yesterday, strategy_type: "trend_compounder", recommendation_value: "watch", confidence: "high", ranking_score: 72, entry_timing: "optimal")
    create_analysis(recommendation: prev_b, analysis_date: Date.yesterday, strategy_type: "trend_compounder", recommendation_value: "watch", confidence: "high", ranking_score: 71, entry_timing: "optimal")
    current_one = create_analysis(recommendation: current_c, analysis_date: Date.current, strategy_type: "trend_compounder", recommendation_value: "watch", confidence: "high", ranking_score: 77, entry_timing: "optimal")
    current_two = create_analysis(recommendation: current_d, analysis_date: Date.current, strategy_type: "trend_compounder", recommendation_value: "watch", confidence: "high", ranking_score: 76, entry_timing: "optimal")
    current_three = create_analysis(recommendation: current_e, analysis_date: Date.current, strategy_type: "trend_compounder", recommendation_value: "watch", confidence: "high", ranking_score: 75, entry_timing: "optimal")

    alerts = Signals::AlertGenerator.call(current_analyses: [current_one, current_two, current_three])

    assert_includes alerts.map(&:alert_type), "sub_theme_strengthening"
  end

  private

  def create_recommendation(symbol:, strategy_type:, source: "ChartingLens", theme: "general", sub_theme: "unknown")
    SignalRecommendation.create!(
      symbol: symbol,
      source: source,
      recommendation_date: Date.current,
      status: "new",
      strategy_type: strategy_type,
      theme: theme,
      sub_theme: sub_theme
    )
  end

  def create_analysis(recommendation:, analysis_date:, strategy_type: recommendation.strategy_type, recommendation_value:, confidence:, ranking_score:, entry_timing:, compounder_score: nil, dividend_yield: nil, total_return_1y: nil, buy_now_eligible: false, reward_risk_ratio: nil, pullback_quality_score: nil)
    SignalAnalysis.create!(
      signal_recommendation: recommendation,
      analysis_date: analysis_date,
      source: "rules",
      strategy_type: strategy_type,
      theme: recommendation.theme,
      recommendation: recommendation_value,
      confidence: confidence,
      deterministic_score: ranking_score,
      ranking_score: ranking_score,
      compounder_score: compounder_score,
      dividend_yield: dividend_yield,
      total_return_1y: total_return_1y,
      entry_timing: entry_timing,
      buy_now_eligible: buy_now_eligible,
      reward_risk_ratio: reward_risk_ratio,
      pullback_quality_score: pullback_quality_score,
      summary: "Test summary",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
  end
end
