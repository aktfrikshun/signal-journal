require "test_helper"

class DashboardFlowTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    PriceSnapshot.delete_all
    SystemHeartbeat.delete_all
    SystemNotification.delete_all
    SignalAlert.delete_all
    SignalIntradayState.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    WatchlistMembership.delete_all
    Watchlist.delete_all
    SignalRecommendation.delete_all
    clear_enqueued_jobs
  end

  test "dashboard shows scheduled pricing and analysis status" do
    signal = SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      last_price: 87.91,
      latest_price_at: Time.current
    )
    watchlist = Watchlist.create!(name: "Active Focus", active: true)
    watchlist.watchlist_memberships.create!(signal_recommendation: signal)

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
    assert_match "Active Watchlists", response.body
    assert_match "Active Focus", response.body
    assert_match "Intraday monitor:", response.body
    assert_match "Analysis refresh:", response.body
    assert_match "Last successful price refresh:", response.body
    assert_match "Stale symbols remaining:", response.body
    refute_match "Refresh Prices", response.body
    assert_match "Refresh Compounders", response.body
    refute_match "Run Market Pulse", response.body
    refute_match "Run Analysis", response.body
    assert_match "Generate Chloe Brief", response.body
  end

  test "dashboard can enqueue manual price refresh" do
    signal = SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
    watchlist = Watchlist.create!(name: "Active Focus", active: true)
    watchlist.watchlist_memberships.create!(signal_recommendation: signal)

    assert_enqueued_with(job: RefreshStalePricesJob) do
      post enqueue_price_refresh_path
    end

    assert_redirected_to root_path
    follow_redirect!
    assert_match "Queued price refresh", response.body
  end

  test "dashboard can enqueue compounder universe refresh" do
    assert_enqueued_with(job: RefreshCompounderUniverseJob) do
      post enqueue_compounder_refresh_path
    end

    assert_redirected_to root_path
    follow_redirect!
    assert_match "Queued compounder universe refresh", response.body
  end

  test "dashboard shows chloe brief link when analysis exists" do
    signal = SignalRecommendation.create!(
      symbol: "AAPL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
    analysis = SignalAnalysis.create!(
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
    SignalIntradayState.create!(
      signal_recommendation: signal,
      signal_analysis: analysis,
      symbol: "AAPL",
      last_price: 100,
      last_checked_at: Time.current,
      last_entry_timing: "optimal",
      last_recommendation: "watch",
      last_score: 55
    )

    SystemHeartbeat.record_success!("scheduler_pulse", at: Time.current, summary: "Pulse ok", metadata: {})
    SystemHeartbeat.record_success!("market_pulse", at: Time.current, summary: "Cycle ok", metadata: {})
    SystemHeartbeat.record_success!("notification_dispatch", at: Time.current, summary: "Notified", metadata: {})

    get root_path

    assert_response :success
    assert_match "Chloe Summary Strip", response.body
    assert_match "Generate Chloe Brief", response.body
    assert_match "Run Narrative", response.body
    assert_match "Recent Notifications", response.body
    assert_match "Recent Alerts", response.body
    assert_match "Live Monitoring Active", response.body
    assert_match "Top Opportunities", response.body
    assert_match "Primary Watchlist", response.body
    assert_match "Full Signal Table", response.body
    assert_match "data-controller=\"ag-grid-table\"", response.body
  end

  test "dashboard surfaces recent notifications and monitoring heartbeat state" do
    SystemHeartbeat.record_success!("scheduler_pulse", at: Time.current, summary: "Pulse ok", metadata: {})
    SystemHeartbeat.record_success!("market_pulse", at: Time.current, summary: "Cycle ok", metadata: {})
    SystemNotification.create!(
      kind: "breakout_confirmed",
      title: "Breakout Confirmed",
      message: "EXE moved into Buy Now.",
      severity: "high",
      symbol: "EXE",
      triggered_at: Time.current
    )

    get root_path

    assert_response :success
    assert_match "Recent Notifications", response.body
    assert_match "Breakout Confirmed", response.body
    assert_match "Engine healthy", response.body
    assert_match "Last scheduler pulse:", response.body
    assert_match "turbo-cable-stream-source", response.body
  end

  test "dashboard surfaces recent alerts and can filter to alerted signals" do
    alerted_signal = SignalRecommendation.create!(
      symbol: "EXE",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "breakout_trade"
    )
    quiet_signal = SignalRecommendation.create!(
      symbol: "PWR",
      source: "ThemeWatch",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure"
    )

    alerted_analysis = SignalAnalysis.create!(
      signal_recommendation: alerted_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "buy_now",
      confidence: "high",
      deterministic_score: 86,
      ranking_score: 86,
      entry_timing: "optimal",
      summary: "Actionable setup",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    SignalAnalysis.create!(
      signal_recommendation: quiet_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "trend_compounder",
      recommendation: "watch",
      confidence: "high",
      deterministic_score: 71,
      ranking_score: 71,
      entry_timing: "optimal",
      summary: "Quiet setup",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    SignalAlert.create!(
      symbol: "EXE",
      signal_analysis: alerted_analysis,
      alert_type: "entered_elite_tier",
      category: "ranking",
      message: "EXE entered the elite tier.",
      severity: "high",
      triggered_at: Time.current,
      metadata: {}.to_json
    )

    get dashboard_path

    assert_response :success
    assert_match "EXE entered the elite tier.", response.body
    assert_match "Recent alert", response.body

    get dashboard_path(recent_alerts: true)

    assert_response :success
    assert_match "EXE", response.body
    refute_match "PWR", response.body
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
      compounder_score: 41,
      pullback_quality_score: 16,
      total_return_1y: 18.4,
      total_return_3y: 45.2,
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

  test "dashboard shows compounder return data when filtered to compounders" do
    signal = SignalRecommendation.create!(
      symbol: "NEE",
      source: "Manual",
      recommendation_date: Date.current,
      status: "watching",
      strategy_type: "dividend_compounder",
      theme: "utility_scale_energy",
      sub_theme: "utility",
      dividend_yield: 2.9,
      last_price: 71,
      latest_price_at: Time.current
    )

    SignalAnalysis.create!(
      signal_recommendation: signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "dividend_compounder",
      theme: "utility_scale_energy",
      recommendation: "watch",
      confidence: "high",
      deterministic_score: 78,
      ranking_score: 78,
      compounder_score: 43,
      dividend_yield: 2.9,
      total_return_1y: 15.4,
      total_return_3y: 42.8,
      entry_timing: "optimal",
      summary: "Dividend compounder setup",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    get dashboard_path(strategy_group: "compounder")

    assert_response :success
    assert_match "Yield", response.body
    assert_match "1Y TR", response.body
    assert_match "3Y TR", response.body
    assert_match "15%", response.body
  end

  test "dashboard filters by search and recommendation" do
    signal = SignalRecommendation.create!(
      symbol: "ETN",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "breakout_trade",
      last_price: 101,
      latest_price_at: Time.current
    )
    SignalAnalysis.create!(
      signal_recommendation: signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      theme: "general",
      recommendation: "watch",
      confidence: "high",
      deterministic_score: 73,
      ranking_score: 73,
      entry_timing: "early",
      starter_candidate: true,
      pre_breakout_score: 58,
      summary: "Starter setup",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    get dashboard_path(search: "etn", recommendation: "watch")

    assert_response :success
    assert_match "ETN", response.body
    assert_match "Primary Watchlist", response.body
    assert_match "Recommendation:</strong> Watch", response.body
  end

  test "dashboard promotes primary watchlist in watchful mode" do
    signal = SignalRecommendation.create!(
      symbol: "ETN",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "breakout_trade",
      theme: "general",
      last_price: 101,
      latest_price_at: Time.current
    )

    SignalAnalysis.create!(
      signal_recommendation: signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      theme: "general",
      recommendation: "watch",
      confidence: "high",
      deterministic_score: 62,
      ranking_score: 62,
      entry_timing: "early",
      starter_candidate: true,
      pre_breakout_score: 55,
      summary: "Starter setup",
      good_reasons: [].to_json,
      bad_reasons: ["Breakout has not triggered yet"].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )

    get dashboard_path

    assert_response :success
    assert_match "Primary Watchlist", response.body
    assert_match "1 starter candidate is worth stalking", response.body
  end
end
