require "test_helper"

class SignalAnalysisTest < ActiveSupport::TestCase
  setup do
    @symbol_sequence = 0
  end

  def build_analysis(attributes = {})
    @symbol_sequence += 1
    symbol = attributes.delete(:symbol)
    signal = attributes.delete(:signal_recommendation) || SignalRecommendation.create!(
      symbol: symbol || "AAPL#{@symbol_sequence}",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )

    SignalAnalysis.new(
      {
        signal_recommendation: signal,
        analysis_date: Date.current,
        source: "rules",
        recommendation: "watch",
        confidence: "medium",
        deterministic_score: 55,
        momentum_score: 18,
        breakout_score: 14,
        buy_now_eligible: false,
        ranking_score: 55,
        good_reasons: ["Strong entry score"].to_json,
        momentum_notes: ["Price is above the 10-day average"].to_json,
        breakout_notes: ["Breakout has not triggered yet"].to_json,
        bad_reasons: ["Missing stop"].to_json,
        what_to_watch: ["Needs fresh price update"].to_json,
        metadata: { has_open_trade: false, missing_fields: ["stop"] }.to_json
      }.merge(attributes)
    )
  end

  test "is valid with required attributes" do
    assert build_analysis.valid?
  end

  test "requires unique signal, date, and source combination" do
    analysis = build_analysis
    analysis.save!

    duplicate = build_analysis(signal_recommendation: analysis.signal_recommendation)
    assert_not duplicate.valid?
  end

  test "parses persisted lists and metadata" do
    analysis = build_analysis.save!
    record = SignalAnalysis.last

    assert_equal ["Strong entry score"], record.good_reasons_list
    assert_equal ["Price is above the 10-day average"], record.momentum_notes_list
    assert_equal ["Breakout has not triggered yet"], record.breakout_notes_list
    assert_equal ["Missing stop"], record.bad_reasons_list
    assert_equal ["Needs fresh price update"], record.what_to_watch_list
    assert_equal ["stop"], record.missing_fields
    assert_not record.has_open_trade?
    assert record.data_incomplete?
  end

  test "entry timing helper methods reflect persisted classification" do
    analysis = build_analysis(entry_timing: "optimal")

    assert analysis.valid?
    assert analysis.optimal_entry?
    assert_not analysis.early_entry?
    assert_not analysis.late_entry?
  end

  test "query helpers are composable and order by ranking score" do
    breakout = build_analysis(
      symbol: "BRK1",
      strategy_type: "breakout_trade",
      recommendation: "buy_now",
      confidence: "high",
      ranking_score: 82,
      deterministic_score: 82,
      entry_timing: "optimal",
      theme: "power_demand"
    )
    breakout.save!

    lower_breakout = build_analysis(
      symbol: "BRK2",
      strategy_type: "breakout_trade",
      recommendation: "watch",
      confidence: "high",
      ranking_score: 68,
      deterministic_score: 68,
      entry_timing: "optimal",
      theme: "power_demand"
    )
    lower_breakout.save!

    weak_breakout = build_analysis(
      symbol: "BRK3",
      strategy_type: "breakout_trade",
      recommendation: "skip",
      confidence: "low",
      ranking_score: 40,
      deterministic_score: 40,
      entry_timing: "late",
      theme: "general"
    )
    weak_breakout.save!

    elite_symbols = SignalAnalysis.elite_trade_setups.pluck(:ranking_score, :signal_recommendation_id)
    ordered_symbols = SignalAnalysis.elite_trade_setups.includes(:signal_recommendation).map { |analysis| analysis.signal_recommendation.symbol }

    assert_equal ["BRK1", "BRK2"], ordered_symbols
    assert_equal [82.0, 68.0], elite_symbols.map(&:first)
    assert_equal ["BRK1", "BRK2"], SignalAnalysis.high_confidence.optimal_entries.for_theme("power_demand").elite_trade_setups.includes(:signal_recommendation).map { |analysis| analysis.signal_recommendation.symbol }
  end

  test "compounder and sub theme queries filter in the database" do
    trend = build_analysis(
      symbol: "PWR1",
      strategy_type: "trend_compounder",
      recommendation: "watch",
      confidence: "high",
      ranking_score: 74,
      deterministic_score: 74,
      entry_timing: "optimal",
      theme: "grid_infrastructure",
      signal_recommendation: SignalRecommendation.create!(
        symbol: "PWR1",
        source: "ThemeWatch",
        recommendation_date: Date.current,
        status: "new",
        strategy_type: "trend_compounder",
        theme: "grid_infrastructure",
        sub_theme: "transmission"
      )
    )
    trend.save!

    dividend = build_analysis(
      symbol: "NEE1",
      strategy_type: "dividend_compounder",
      recommendation: "buy_now",
      confidence: "medium",
      ranking_score: 71,
      deterministic_score: 71,
      entry_timing: "optimal",
      theme: "utility_scale_energy",
      signal_recommendation: SignalRecommendation.create!(
        symbol: "NEE1",
        source: "Manual",
        recommendation_date: Date.current,
        status: "new",
        strategy_type: "dividend_compounder",
        theme: "utility_scale_energy",
        sub_theme: "utility"
      )
    )
    dividend.save!

    low_compounder = build_analysis(
      symbol: "CMP3",
      strategy_type: "trend_compounder",
      recommendation: "skip",
      confidence: "low",
      ranking_score: 42,
      deterministic_score: 42,
      entry_timing: "late",
      theme: "general",
      signal_recommendation: SignalRecommendation.create!(
        symbol: "CMP3",
        source: "Manual",
        recommendation_date: Date.current,
        status: "new",
        strategy_type: "trend_compounder",
        theme: "general",
        sub_theme: "software"
      )
    )
    low_compounder.save!

    assert_equal ["PWR1", "NEE1"], SignalAnalysis.elite_compounders.includes(:signal_recommendation).map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["PWR1"], SignalAnalysis.for_sub_theme("transmission").elite_compounders.includes(:signal_recommendation).map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["NEE1"], SignalAnalysis.for_theme("utility_scale_energy").elite_compounders.includes(:signal_recommendation).map { |analysis| analysis.signal_recommendation.symbol }
  end

  test "strategy group queries stay composable for reporting surfaces" do
    breakout = build_analysis(
      symbol: "BRKG",
      strategy_type: "breakout_trade",
      recommendation: "buy_now",
      confidence: "high",
      ranking_score: 80,
      deterministic_score: 80,
      entry_timing: "optimal",
      theme: "general"
    )
    breakout.save!

    compounder = build_analysis(
      symbol: "CMPG",
      strategy_type: "trend_compounder",
      recommendation: "watch",
      confidence: "high",
      ranking_score: 72,
      deterministic_score: 72,
      entry_timing: "optimal",
      theme: "grid_infrastructure"
    )
    compounder.save!

    assert_equal "trade_setup", breakout.strategy_group
    assert_equal "compounder", compounder.strategy_group
    assert_equal ["BRKG"], SignalAnalysis.by_strategy_group("trade_setup").includes(:signal_recommendation).map { |analysis| analysis.signal_recommendation.symbol }
    assert_equal ["CMPG"], SignalAnalysis.by_strategy_group("compounder").for_theme("grid_infrastructure").includes(:signal_recommendation).map { |analysis| analysis.signal_recommendation.symbol }
  end
end
