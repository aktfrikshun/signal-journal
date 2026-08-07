require "test_helper"

class Signals::MonitoredUniverseTest < ActiveSupport::TestCase
  setup do
    SignalAlert.delete_all
    SignalAnalysis.delete_all
    WatchlistMembership.delete_all
    Watchlist.delete_all
    SignalRecommendation.delete_all
  end

  test "returns elite, starter, compounder, and recently alerted rows" do
    watchlist = Watchlist.create!(name: "Monitor", active: true)
    elite_signal = SignalRecommendation.create!(symbol: "EXE", source: "ChartingLens", recommendation_date: Date.current, status: "new", strategy_type: "breakout_trade")
    starter_signal = SignalRecommendation.create!(symbol: "ETN", source: "ChartingLens", recommendation_date: Date.current, status: "new", strategy_type: "breakout_trade")
    compounder_signal = SignalRecommendation.create!(symbol: "PWR", source: "ThemeWatch", recommendation_date: Date.current, status: "new", strategy_type: "trend_compounder")
    alerted_signal = SignalRecommendation.create!(symbol: "CEG", source: "ThemeWatch", recommendation_date: Date.current, status: "new", strategy_type: "trend_compounder")

    elite = create_analysis(elite_signal, recommendation: "buy_now", confidence: "high", ranking_score: 88, entry_timing: "optimal")
    starter = create_analysis(starter_signal, recommendation: "watch", confidence: "high", ranking_score: 62, starter_candidate: true, entry_timing: "early")
    compounder = create_analysis(compounder_signal, strategy_type: "trend_compounder", recommendation: "watch", confidence: "medium", ranking_score: 72, entry_timing: "optimal")
    alerted = create_analysis(alerted_signal, strategy_type: "trend_compounder", recommendation: "watch", confidence: "high", ranking_score: 41, entry_timing: "optimal")
    [elite_signal, starter_signal, compounder_signal, alerted_signal].each do |signal|
      watchlist.watchlist_memberships.create!(signal_recommendation: signal)
    end

    SignalAlert.create!(
      symbol: "CEG",
      signal_analysis: alerted,
      alert_type: "entered_elite_tier",
      category: "ranking",
      message: "CEG entered the elite tier.",
      severity: "high",
      triggered_at: Time.current,
      metadata: {}.to_json
    )

    rows = Signals::MonitoredUniverse.call(date: Date.current, limit: 10)

    assert_includes rows, elite
    assert_includes rows, starter
    assert_includes rows, compounder
    assert_includes rows, alerted
  end

  private

  def create_analysis(signal, strategy_type: signal.strategy_type || "breakout_trade", recommendation:, confidence:, ranking_score:, entry_timing:, starter_candidate: false)
    SignalAnalysis.create!(
      signal_recommendation: signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: strategy_type,
      recommendation: recommendation,
      confidence: confidence,
      deterministic_score: ranking_score,
      ranking_score: ranking_score,
      starter_candidate: starter_candidate,
      entry_timing: entry_timing,
      summary: "Test",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
  end
end
