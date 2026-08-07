require "test_helper"

class Signals::ChloeBriefBuilderTest < ActiveSupport::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
    @sequence = 0
  end

  def create_analysis(symbol:, recommendation:, deterministic_score:, strategy_type: "breakout_trade", theme: "general", sub_theme: "unknown", dividend_yield: nil, dividend_growth_years: nil, quote_quality: "ok", fallback_used: false, data_incomplete: false, starter_candidate: false, pre_breakout_score: nil, starter_candidate_reasons: [], entry_timing: nil, compounder_explanation: nil)
    @sequence += 1
    signal = SignalRecommendation.create!(
      symbol: symbol,
      source: "ChloeBriefTest#{@sequence}",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: strategy_type,
      theme: theme,
      sub_theme: sub_theme,
      entry_score: 80,
      win_rate: 55,
      chartinglens_entry_price: 100,
      target_price: 120,
      stop_loss_price: 95,
      dividend_yield: dividend_yield,
      dividend_growth_years: dividend_growth_years,
      last_price: 105,
      latest_price_at: Time.current
    )

    SignalAnalysis.create!(
      signal_recommendation: signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: strategy_type,
      theme: theme,
      recommendation: recommendation,
      confidence: "medium",
      deterministic_score: deterministic_score,
      ranking_score: deterministic_score,
      momentum_score: 18,
      breakout_score: 14,
      pre_breakout_score: pre_breakout_score,
      compounder_score: strategy_type == "breakout_trade" ? nil : 42,
      theme_alignment_score: theme == "general" ? 0 : 20,
      buy_now_eligible: false,
      starter_candidate: starter_candidate,
      starter_candidate_reasons: starter_candidate_reasons.to_json,
      entry_timing: entry_timing,
      reward_risk_ratio: 2.1,
      paper_return_pct: 2.5,
      summary: "Worth watching for confirmation.",
      good_reasons: ["Strong setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Watch resistance"].to_json,
      metadata: {
        quote_quality: quote_quality,
        quote_status: quote_quality == "ok" ? "real" : quote_quality,
        quote_fallback_used: fallback_used,
        missing_fields: data_incomplete ? ["target"] : [],
        compounder_explanation: compounder_explanation,
        provisional: quote_quality.in?(%w[stale missing])
      }.to_json
    )
  end

  test "includes expected header summary and top watch candidates" do
    create_analysis(symbol: "BUY1", recommendation: "buy_now", deterministic_score: 80)
    create_analysis(symbol: "WATCH1", recommendation: "watch", deterministic_score: 72)
    create_analysis(symbol: "WATCH2", recommendation: "watch", deterministic_score: 69)
    create_analysis(symbol: "WATCH3", recommendation: "watch", deterministic_score: 65)
    create_analysis(symbol: "WATCH4", recommendation: "watch", deterministic_score: 61)
    create_analysis(symbol: "WATCH5", recommendation: "watch", deterministic_score: 58)
    create_analysis(symbol: "WATCH6", recommendation: "watch", deterministic_score: 55)

    builder = Signals::ChloeBriefBuilder.new(analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation))
    text = builder.to_text

    assert_match "Signal Journal Chloe Brief", text
    assert_match "Signals analyzed: 7", text
    assert_match "Buy now: 1", text
    assert_match "Watch: 6", text
    assert_match "1. BUY1", text
    assert_match "2. WATCH1", text
    refute_match "WATCH6", text
  end

  test "excludes fallback and incomplete names by default" do
    create_analysis(symbol: "CLEAN1", recommendation: "watch", deterministic_score: 70)
    create_analysis(symbol: "FALL1", recommendation: "watch", deterministic_score: 75, quote_quality: "fallback", fallback_used: true)
    create_analysis(symbol: "MISS1", recommendation: "watch", deterministic_score: 72, data_incomplete: true)

    builder = Signals::ChloeBriefBuilder.new(analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation))
    text = builder.to_text

    assert_match "CLEAN1", text
    refute_match "FALL1", text
    refute_match "MISS1", text
    assert_equal 1, builder.selected_analyses.size
    assert_equal 1, builder.excluded_summary[:fallback_or_suspect_count]
    assert_equal 1, builder.excluded_summary[:incomplete_count]
  end

  test "keeps structurally useful compounders provisional when quotes are stale or missing" do
    create_analysis(
      symbol: "PWR",
      recommendation: "watch",
      deterministic_score: 74,
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      quote_quality: "stale",
      entry_timing: nil,
      compounder_explanation: {
        trend_quality: { status: "strong" },
        volatility_control: { status: "controlled" },
        theme_alignment: { status: "supportive" },
        valuation_extension: { status: "timing_unknown" }
      }
    )

    builder = Signals::ChloeBriefBuilder.new(analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation))
    text = builder.to_text

    assert_match "PWR", text
    assert_match "Stale quotes: 1/1", text
    assert_match "Entry timing: Timing unknown", text
    assert_match "Provisional: yes", text
    assert_equal 1, builder.summary[:provisional_compounder_count]
  end

  test "includes strategy, theme, and dividend fields in the brief" do
    create_analysis(
      symbol: "NEE",
      recommendation: "buy_now",
      deterministic_score: 78,
      strategy_type: "dividend_compounder",
      theme: "power_demand",
      sub_theme: "utility",
      dividend_yield: 2.8,
      dividend_growth_years: 29
    )

    builder = Signals::ChloeBriefBuilder.new(
      analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation),
      title: "Dividend + Power Demand Chloe Brief"
    )
    text = builder.to_text

    assert_match "Dividend + Power Demand Chloe Brief", text
    assert_match "Strategy: Dividend compounder", text
    assert_match "Theme: Power demand / Utility", text
    assert_match "Dividend yield: 2.8%", text
    assert_match "Dividend growth years: 29", text
  end

  test "includes starter candidate details in the brief" do
    create_analysis(
      symbol: "EXE",
      recommendation: "watch",
      deterministic_score: 63,
      starter_candidate: true,
      pre_breakout_score: 57,
      starter_candidate_reasons: ["Setup quality is already strong", "Momentum is close to confirmation"]
    )

    builder = Signals::ChloeBriefBuilder.new(
      analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation)
    )
    text = builder.to_text

    assert_match "Starter candidates: 1", text
    assert_match "Starter candidate: yes", text
    assert_match "Pre-breakout score: 57", text
    assert_match "Starter candidate reasons: Setup quality is already strong; Momentum is close to confirmation", text
  end

  test "includes compounder explanation lens in the brief" do
    create_analysis(
      symbol: "PWR",
      recommendation: "watch",
      deterministic_score: 74,
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      entry_timing: "optimal",
      compounder_explanation: {
        trend_quality: { status: "strong" },
        volatility_control: { status: "controlled" },
        theme_alignment: { status: "supportive" },
        valuation_extension: { status: "supported_pullback" }
      }
    )

    builder = Signals::ChloeBriefBuilder.new(
      analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation)
    )
    text = builder.to_text

    assert_match "Entry timing: Optimal", text
    assert_match "Compounder lens: Trend quality: strong; Volatility: controlled; Theme: supportive; Extension: supported_pullback", text
  end

  test "builds structured payload for top opportunities avoid traps and emerging trends" do
    create_analysis(
      symbol: "ELITE1",
      recommendation: "buy_now",
      deterministic_score: 82,
      strategy_type: "breakout_trade",
      entry_timing: "optimal"
    )
    create_analysis(
      symbol: "ELITE2",
      recommendation: "watch",
      deterministic_score: 69,
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      sub_theme: "transmission",
      entry_timing: "optimal",
      compounder_explanation: {
        trend_quality: { status: "strong" },
        volatility_control: { status: "controlled" },
        theme_alignment: { status: "supportive" },
        valuation_extension: { status: "supported_pullback" }
      }
    )
    create_analysis(
      symbol: "TRAP1",
      recommendation: "skip",
      deterministic_score: 41,
      strategy_type: "breakout_trade",
      entry_timing: "late",
      quote_quality: "suspect"
    )
    create_analysis(
      symbol: "GRID1",
      recommendation: "watch",
      deterministic_score: 66,
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      sub_theme: "transmission",
      entry_timing: "optimal"
    )

    builder = Signals::ChloeBriefBuilder.new(
      analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation)
    )
    payload = builder.structured_payload

    assert_equal ["ELITE1", "ELITE2", "GRID1"], payload[:top_opportunities].map { |row| row[:symbol] }
    assert_equal ["TRAP1"], payload[:avoid_traps].map { |row| row[:symbol] }
    assert_equal "grid_infrastructure", payload[:emerging_trends].first[:theme]
    assert_equal "transmission", payload[:emerging_trends].first[:sub_theme]
    assert_equal ["ELITE2", "GRID1"], payload[:emerging_trends].first[:symbols]
  end

  test "existing text output remains intact while structured payload is available" do
    create_analysis(symbol: "BUY1", recommendation: "buy_now", deterministic_score: 80, entry_timing: "optimal")
    builder = Signals::ChloeBriefBuilder.new(
      analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation)
    )

    text = builder.to_text

    assert_match "Signal Journal Chloe Brief", text
    assert_match "Top candidates:", text
    assert builder.structured_payload[:top_opportunities].present?
    assert builder.structured_payload.key?(:avoid_traps)
    assert builder.structured_payload.key?(:emerging_trends)
  end

  test "summary includes derived strategy groups for Chloe reporting" do
    create_analysis(symbol: "EXE", recommendation: "buy_now", deterministic_score: 82, strategy_type: "breakout_trade")
    create_analysis(symbol: "PWR", recommendation: "watch", deterministic_score: 74, strategy_type: "trend_compounder", theme: "grid_infrastructure")

    builder = Signals::ChloeBriefBuilder.new(
      analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation)
    )

    assert_equal({"trade_setup" => 1, "compounder" => 1}, builder.summary[:strategy_group_counts])
    assert_match "By strategy group: Trade setup: 1, Compounder: 1", builder.to_text
  end
end
