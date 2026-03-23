require "test_helper"

class SignalAnalysisTest < ActiveSupport::TestCase
  setup do
    @symbol_sequence = 0
  end

  def build_analysis(attributes = {})
    @symbol_sequence += 1
    signal = SignalRecommendation.create!(
      symbol: attributes.delete(:symbol) || "AAPL#{@symbol_sequence}",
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
end
