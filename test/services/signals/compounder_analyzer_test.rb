require "test_helper"

class Signals::CompounderAnalyzerTest < ActiveSupport::TestCase
  def build_trend_profile(attributes = {})
    {
      score: 40,
      notes: ["Price is above the 20-day average."],
      flags: ["Above 20-day"],
      above_20: true,
      above_50: true,
      higher_lows: true,
      pullback_held: true,
      moderate_volatility: true,
      erratic: false,
      trend_broken: false,
      positive_trend: true,
      extended_above_trend: false,
      yield_trap: false,
      time_series_source: "test",
      time_series_unavailable_reason: nil
    }.merge(attributes)
  end

  def build_recommendation(attributes = {})
    SignalRecommendation.new(
      {
        symbol: "PWR",
        source: "ThemeWatch",
        recommendation_date: Date.current,
        status: "new",
        strategy_type: "trend_compounder",
        theme: "grid_infrastructure",
        last_price: 120,
        price_return_1y: 18.5,
        price_return_3y: 52.0,
        total_return_1y: 18.5,
        total_return_3y: 52.0
      }.merge(attributes)
    )
  end

  def build_compounder_metrics(attributes = {})
    {
      trend_quality_score: 25,
      volatility_control_score: 15,
      pullback_quality_score: 20,
      valuation_extension_score: 15,
      dividend_quality_score: nil
    }.merge(attributes)
  end

  def build_return_profile(attributes = {})
    {
      price_return_1y: 18.5,
      price_return_3y: 52.0,
      total_return_1y: 18.5,
      total_return_3y: 52.0
    }.merge(attributes)
  end

  test "trend compounder returns stable recommendation and explanation payload" do
    recommendation = build_recommendation(strategy_type: "trend_compounder")
    scorecard = Signals::Scoring::TrendScorer.new(
      missing_fields: [],
      quote_flags: { quote_quality: "ok" },
      trend: build_trend_profile,
      theme_score: 20
    ).scorecard

    result = Signals::CompounderAnalyzer.analyze(
      recommendation: recommendation,
      strategy_type: "trend_compounder",
      quote_flags: { quote_quality: "ok" },
      missing_fields: [],
      trend: build_trend_profile,
      return_profile: build_return_profile,
      compounder_metrics: build_compounder_metrics,
      theme_score: 20,
      scorecard: scorecard
    )

    assert_equal "watch", result[:recommendation]
    assert_equal result[:ranking_score], result[:deterministic_score]
    assert_equal "optimal", result[:entry_timing]
    assert_equal 25, result[:trend_quality_score]
    assert_equal 18.5, result[:price_return_1y]
    assert_equal "strong", result[:explanation_payload].dig(:trend_quality, :status)
    assert_equal "controlled", result[:explanation_payload].dig(:volatility_control, :status)
    assert_equal "supportive", result[:explanation_payload].dig(:theme_alignment, :status)
    assert_equal "supported_pullback", result[:explanation_payload].dig(:valuation_extension, :status)
    assert_equal 52.0, result[:explanation_payload].dig(:return_profile, :total_return_3y)
  end

  test "dividend support stays additive rather than required" do
    recommendation = build_recommendation(
      strategy_type: "dividend_compounder",
      dividend_yield: nil,
      dividend_growth_years: nil
    )
    trend = build_trend_profile(score: 35, above_50: true, pullback_held: true)
    scorecard = Signals::Scoring::DividendScorer.new(
      recommendation: recommendation,
      missing_fields: ["dividend_yield"],
      quote_flags: { quote_quality: "ok" },
      trend: trend,
      theme_score: 15
    ).scorecard

    result = Signals::CompounderAnalyzer.analyze(
      recommendation: recommendation,
      strategy_type: "dividend_compounder",
      quote_flags: { quote_quality: "ok" },
      missing_fields: ["dividend_yield"],
      trend: trend,
      return_profile: build_return_profile(total_return_1y: 14.0, total_return_3y: 42.0),
      compounder_metrics: build_compounder_metrics(dividend_quality_score: 5),
      theme_score: 15,
      scorecard: scorecard
    )

    assert_includes %w[watch skip], result[:recommendation]
    assert result[:explanation_payload].key?(:dividend_support)
    assert_nil result[:explanation_payload][:dividend_support][:dividend_yield]
    assert_equal 5, result[:dividend_quality_score]
  end

  test "extended compounder is explained as late and extended" do
    trend = build_trend_profile(extended_above_trend: true, pullback_held: false)
    recommendation = build_recommendation(strategy_type: "trend_compounder")
    scorecard = Signals::Scoring::TrendScorer.new(
      missing_fields: [],
      quote_flags: { quote_quality: "ok" },
      trend: trend,
      theme_score: 5
    ).scorecard

    result = Signals::CompounderAnalyzer.analyze(
      recommendation: recommendation,
      strategy_type: "trend_compounder",
      quote_flags: { quote_quality: "ok" },
      missing_fields: [],
      trend: trend,
      return_profile: build_return_profile,
      compounder_metrics: build_compounder_metrics(valuation_extension_score: 0, pullback_quality_score: 5),
      theme_score: 5,
      scorecard: scorecard
    )

    assert_equal "late", result[:entry_timing]
    assert_equal "extended", result[:explanation_payload].dig(:valuation_extension, :status)
  end

  test "stale quote data keeps a structurally strong compounder provisional instead of dead" do
    recommendation = build_recommendation(strategy_type: "trend_compounder")
    scorecard = Signals::Scoring::TrendScorer.new(
      missing_fields: [],
      quote_flags: { quote_quality: "stale" },
      trend: build_trend_profile,
      theme_score: 20
    ).scorecard

    result = Signals::CompounderAnalyzer.analyze(
      recommendation: recommendation,
      strategy_type: "trend_compounder",
      quote_flags: { quote_quality: "stale" },
      missing_fields: [],
      trend: build_trend_profile,
      return_profile: build_return_profile,
      compounder_metrics: build_compounder_metrics,
      theme_score: 20,
      scorecard: scorecard
    )

    assert_equal "watch", result[:recommendation]
    assert_nil result[:entry_timing]
    assert_equal "low", result[:confidence]
    assert_equal true, result[:provisional]
    assert_equal "timing_unknown", result[:explanation_payload].dig(:valuation_extension, :status)
  end
end
