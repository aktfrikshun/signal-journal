require "test_helper"

class Signals::IntradayStateEvaluatorTest < ActiveSupport::TestCase
  setup do
    SignalIntradayState.delete_all
    SignalAnalysis.delete_all
    SignalRecommendation.delete_all
  end

  test "emits breakout and momentum events when price crosses resistance" do
    recommendation = SignalRecommendation.create!(
      symbol: "EXE",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "breakout_trade",
      chartinglens_entry_price: 100,
      resistance_price: 110,
      support_price: 98,
      target_price: 125,
      last_price: 112
    )
    analysis = create_analysis(recommendation, strategy_type: "breakout_trade", recommendation_value: "watch", entry_timing: "early")
    previous_state = SignalIntradayState.new(
      signal_recommendation: recommendation,
      signal_analysis: analysis,
      symbol: "EXE",
      last_price: 108,
      last_checked_at: 5.minutes.ago,
      last_entry_timing: "early",
      last_recommendation: "watch"
    )

    result = Signals::IntradayStateEvaluator.call(
      analysis: analysis,
      previous_state: previous_state,
      minimum_price_move_pct: 1.0
    )

    assert_equal "optimal", result[:state_attributes][:last_entry_timing]
    assert_equal "buy_now", result[:state_attributes][:last_recommendation]
    assert_includes result[:events].map { |event| event[:alert_type] }, "breakout_confirmed"
    assert_includes result[:events].map { |event| event[:alert_type] }, "rapid_momentum_shift"
  end

  test "emits compounder pullback and late-entry transitions" do
    recommendation = SignalRecommendation.create!(
      symbol: "NEE",
      source: "Manual",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "dividend_compounder",
      chartinglens_entry_price: 70,
      support_price: 69.5,
      last_price: 69.8
    )
    analysis = create_analysis(recommendation, strategy_type: "dividend_compounder", recommendation_value: "watch", entry_timing: "early")
    previous_state = SignalIntradayState.new(
      signal_recommendation: recommendation,
      signal_analysis: analysis,
      symbol: "NEE",
      last_price: 73,
      last_checked_at: 5.minutes.ago,
      last_entry_timing: "early",
      last_recommendation: "watch"
    )

    result = Signals::IntradayStateEvaluator.call(
      analysis: analysis,
      previous_state: previous_state,
      minimum_price_move_pct: 10.0
    )

    assert_equal "optimal", result[:state_attributes][:last_entry_timing]
    assert_includes result[:events].map { |event| event[:alert_type] }, "pullback_to_optimal_entry"
  end

  private

  def create_analysis(recommendation, strategy_type:, recommendation_value:, entry_timing:)
    SignalAnalysis.create!(
      signal_recommendation: recommendation,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: strategy_type,
      recommendation: recommendation_value,
      confidence: "high",
      deterministic_score: 72,
      ranking_score: 72,
      starter_candidate: strategy_type == "breakout_trade",
      summary: "Test setup",
      entry_timing: entry_timing,
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
  end
end
