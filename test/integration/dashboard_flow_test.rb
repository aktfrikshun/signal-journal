require "test_helper"

class DashboardFlowTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
    clear_enqueued_jobs
  end

  test "dashboard shows manual pricing refresh status" do
    signal = SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      last_price: 87.91,
      latest_price_at: Time.current
    )

    PriceSnapshot.create!(
      signal_recommendation: signal,
      symbol: "MRVL",
      snapshot_at: Time.current,
      price: 87.91,
      day_high: 88.5,
      day_low: 86.7,
      volume: 123_456,
      provider: "twelvedata",
      fallback_used: false,
      quote_quality: "ok"
    )

    get root_path

    assert_response :success
    assert_match "Background Pricing Refresh", response.body
    assert_match "Last successful price refresh:", response.body
    assert_match "Stale symbols remaining:", response.body
    assert_match "Start Price Refresh", response.body
    assert_match "Export Signals Backup", response.body
    assert_match "Jobs", response.body
  end

  test "dashboard can enqueue manual price refresh" do
    SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )

    assert_enqueued_with(job: RefreshStalePricesJob) do
      post enqueue_price_refresh_path
    end

    assert_redirected_to root_path
    follow_redirect!
    assert_match "Queued price refresh", response.body
  end

  test "dashboard shows chloe brief link when analysis exists" do
    signal = SignalRecommendation.create!(
      symbol: "AAPL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
    SignalAnalysis.create!(
      signal_recommendation: signal,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 55,
      ranking_score: 55,
      summary: "Worth watching",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: {}.to_json
    )

    get root_path

    assert_response :success
    assert_match "Chloe Summary", response.body
    assert_match "Today&#39;s Brief", response.body
    assert_match "Top Opportunities", response.body
    assert_match "Full Signal Table", response.body
  end

  test "dashboard filters signals by strategy group" do
    trade_signal = SignalRecommendation.create!(
      symbol: "EXE",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "breakout_trade",
      last_price: 101,
      latest_price_at: Time.current
    )
    compounder_signal = SignalRecommendation.create!(
      symbol: "PWR",
      source: "ThemeWatch",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      last_price: 155,
      latest_price_at: Time.current
    )

    SignalAnalysis.create!(
      signal_recommendation: trade_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      theme: "general",
      recommendation: "buy_now",
      confidence: "high",
      deterministic_score: 81,
      ranking_score: 81,
      entry_timing: "optimal",
      summary: "Breakout setup",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
    SignalAnalysis.create!(
      signal_recommendation: compounder_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      recommendation: "watch",
      confidence: "high",
      deterministic_score: 73,
      ranking_score: 73,
      entry_timing: "optimal",
      summary: "Compounder setup",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    get root_path(strategy_group: "trade_setup")

    assert_response :success
    assert_match "EXE", response.body
    refute_match "PWR", response.body
    assert_match "Strategy group:</strong> Trade setup", response.body
  end
end
