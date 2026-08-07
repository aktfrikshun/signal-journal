require "test_helper"

class Signals::GenerateAlertsJobTest < ActiveJob::TestCase
  test "generates alerts for current analyses" do
    SignalAlert.delete_all
    SignalAnalysis.delete_all
    SignalRecommendation.delete_all

    recommendation = SignalRecommendation.create!(
      symbol: "EXE",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "breakout_trade"
    )

    previous = SignalAnalysis.create!(
      signal_recommendation: recommendation,
      analysis_date: Date.yesterday,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "watch",
      confidence: "high",
      deterministic_score: 70,
      ranking_score: 70,
      entry_timing: "early",
      summary: "Earlier setup",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    current = SignalAnalysis.create!(
      signal_recommendation: recommendation,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "buy_now",
      confidence: "high",
      deterministic_score: 87,
      ranking_score: 87,
      entry_timing: "optimal",
      buy_now_eligible: true,
      summary: "Confirmed setup",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    assert_difference -> { SignalAlert.count }, 3 do
      Signals::GenerateAlertsJob.perform_now(signal_analysis_ids: [current.id])
    end

    assert_equal previous.id, SignalAlert.find_by!(alert_type: "breakout_confirmed").previous_signal_analysis_id
  end
end
