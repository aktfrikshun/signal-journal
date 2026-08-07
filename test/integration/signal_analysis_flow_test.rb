require "test_helper"

class SignalAnalysisFlowTest < ActionDispatch::IntegrationTest
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    WatchlistMembership.delete_all
    Watchlist.delete_all
    SignalRecommendation.delete_all

    @signal = SignalRecommendation.create!(
      symbol: "NVDA",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      entry_score: 84,
      win_rate: 58,
      analyst_upside: 21,
      chartinglens_entry_price: 100,
      target_price: 125,
      stop_loss_price: 92,
      support_price: 97,
      resistance_price: 112,
      last_price: 106,
      latest_price_at: Time.current
    )
    watchlist = Watchlist.create!(name: "Daily Focus", active: true, strategy_mode: "trade_setup")
    watchlist.watchlist_memberships.create!(signal_recommendation: @signal)
  end

  test "today page loads" do
    get today_signal_analysis_path

    assert_response :success
    assert_match "Today's Analysis", response.body
    assert_match "Today's signals", response.body
    assert_match "Strategy mix: Breakout trade: 1", response.body
    refute_match "Re-run Analysis With Current Prices", response.body
  end

  test "run_today persists analysis records and redirects back" do
    original_enabled = ENV["ANALYSIS_AI_ENABLED"]
    ENV["ANALYSIS_AI_ENABLED"] = "false"

    assert_difference("SignalAnalysis.count", 1) do
      post run_today_signal_analysis_path
    end

    assert_redirected_to today_signal_analysis_path
    follow_redirect!
    assert_response :success

    analysis = SignalAnalysis.last
    assert_equal @signal, analysis.signal_recommendation
    assert_equal Date.current, analysis.analysis_date
    assert_includes %w[buy_now watch skip], analysis.recommendation
    assert_includes %w[early optimal late], analysis.entry_timing
    assert analysis.summary.present?
  ensure
    ENV["ANALYSIS_AI_ENABLED"] = original_enabled
  end

  test "chloe brief page renders with copyable content" do
    SignalAnalysis.create!(
      signal_recommendation: @signal,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 60,
      ranking_score: 60,
      momentum_score: 18,
      breakout_score: 14,
      buy_now_eligible: false,
      summary: "Worth watching for confirmation.",
      good_reasons: ["Solid setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Track resistance"].to_json,
      metadata: {
        quote_provider: "twelvedata",
        quote_fallback_used: false,
        quote_quality: "ok"
      }.to_json
    )

    get today_chloe_brief_path

    assert_response :success
    assert_match "Breakout Chloe Brief", response.body
    assert_match "Copy for Chloe", response.body
    assert_match "Breakout Chloe Brief", response.body
    assert_match "NVDA", response.body
  end

  test "today page highlights starter candidates" do
    SignalAnalysis.create!(
      signal_recommendation: @signal,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 62,
      ranking_score: 62,
      momentum_score: 24,
      breakout_score: 12,
      pre_breakout_score: 56,
      starter_candidate: true,
      starter_candidate_reasons: ["Setup quality is already strong", "Momentum is close to confirmation"].to_json,
      buy_now_eligible: false,
      summary: "Strong setup quality and momentum, but breakout confirmation has not triggered yet.",
      good_reasons: ["Solid setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Track resistance"].to_json,
      metadata: {
        quote_provider: "twelvedata",
        quote_fallback_used: false,
        quote_quality: "ok"
      }.to_json
    )

    get today_signal_analysis_path

    assert_response :success
    assert_match "Starter candidates", response.body
    assert_match "Starter Candidate", response.body
    assert_match "Pre-breakout", response.body
  end

  test "run_today analyzes existing prices without forcing a refresh" do
    original_enabled = ENV["ANALYSIS_AI_ENABLED"]
    quote_fetcher_singleton = class << MarketData::QuoteFetcher; self; end
    original_fetch_many = MarketData::QuoteFetcher.method(:fetch_many)
    ENV["ANALYSIS_AI_ENABLED"] = "false"

    quote_fetcher_singleton.define_method(:fetch_many) do |symbols, provider_override: nil|
      raise "should not refresh prices during analysis"
    end

    post run_today_signal_analysis_path

    assert_redirected_to today_signal_analysis_path
    @signal.reload
    analysis = SignalAnalysis.last

    assert_equal @signal.id, analysis.signal_recommendation_id
    assert_equal 106.0, @signal.last_price.to_f
    follow_redirect!
    assert_match "Analyzed 1 signal using deterministic rules. Based on current stored prices", response.body
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
    ENV["ANALYSIS_AI_ENABLED"] = original_enabled
  end

  test "run_today surfaces suspicious quote quality without silently skipping the signal" do
    original_enabled = ENV["ANALYSIS_AI_ENABLED"]
    ENV["ANALYSIS_AI_ENABLED"] = "false"

    5.times do |index|
      signal = SignalRecommendation.create!(
        symbol: "REP#{index}",
        source: "ChartingLens",
        recommendation_date: Date.current,
        status: "new",
        entry_score: 82,
        win_rate: 61,
        analyst_upside: 22,
        chartinglens_entry_price: 5 + index,
        target_price: 6 + index,
        stop_loss_price: 4 + index,
        last_price: 100.12,
        latest_price_at: Time.current
      )
      Watchlist.find_by!(name: "Daily Focus").watchlist_memberships.create!(signal_recommendation: signal)
      PriceSnapshot.create!(
        signal_recommendation: signal,
        symbol: signal.symbol,
        snapshot_at: Time.current,
        price: 100.12,
        day_high: 101.0,
        day_low: 99.0,
        volume: 100_000,
        provider: "stub",
        fallback_used: false,
        quote_quality: "ok"
      )
    end

    post run_today_signal_analysis_path
    follow_redirect!

    assert_response :success
    assert_match "quote refresh appears suspicious", response.body

    suspicious_analysis = SignalAnalysis.joins(:signal_recommendation).find_by(signal_recommendations: { symbol: "REP0" })
    assert_equal "watch", suspicious_analysis.recommendation
    assert_equal "suspect", suspicious_analysis.metadata_json["quote_quality"]
    assert_match "Quote suspect", response.body
  ensure
    ENV["ANALYSIS_AI_ENABLED"] = original_enabled
  end

  test "today page shows quote provider coverage from saved analysis" do
    PriceSnapshot.create!(
      signal_recommendation: @signal,
      symbol: "NVDA",
      snapshot_at: Time.current,
      price: 106,
      provider: "twelvedata",
      fallback_used: false,
      quote_quality: "ok"
    )

    SignalAnalysis.create!(
      signal_recommendation: @signal,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "medium",
      ranking_score: 60,
      deterministic_score: 60,
      summary: "Watch for confirmation",
      good_reasons: ["Solid setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Track price action"].to_json,
      metadata: {
        quote_provider: "twelvedata",
        quote_fallback_used: false,
        quote_quality: "ok"
      }.to_json
    )

    fallback_signal = SignalRecommendation.create!(
      symbol: "AAPL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      last_price: 99,
      latest_price_at: Time.current
    )
    Watchlist.find_by!(name: "Daily Focus").watchlist_memberships.create!(signal_recommendation: fallback_signal)
    PriceSnapshot.create!(
      signal_recommendation: fallback_signal,
      symbol: "AAPL",
      snapshot_at: Time.current,
      price: 99,
      provider: "twelvedata",
      fallback_used: true,
      quote_quality: "fallback"
    )
    SignalAnalysis.create!(
      signal_recommendation: fallback_signal,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "low",
      ranking_score: 40,
      deterministic_score: 40,
      summary: "Needs quote verification",
      good_reasons: [].to_json,
      bad_reasons: ["Fallback quote"].to_json,
      what_to_watch: ["Refresh pricing"].to_json,
      metadata: {
        quote_provider: "twelvedata",
        quote_fallback_used: true,
        quote_quality: "fallback"
      }.to_json
    )

    get today_signal_analysis_path

    assert_response :success
    assert_match "Real quotes", response.body
    assert_match "50%", response.body
    assert_match "1/2", response.body
    assert_match "Fallback quotes", response.body
    assert_match "Providers", response.body
    assert_match "twelvedata: 2", response.body
  end

  test "today page flags saved analysis as stale when prices changed after the last run" do
    SignalAnalysis.create!(
      signal_recommendation: @signal,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "medium",
      ranking_score: 60,
      deterministic_score: 60,
      summary: "Watch for confirmation",
      good_reasons: ["Solid setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Track price action"].to_json,
      metadata: {
        quote_provider: "stub",
        quote_fallback_used: true,
        quote_quality: "fallback",
        batch_quote_status: "warning",
        batch_quote_warnings: ["Quote refresh relied heavily on fallback or stub data (1/1 symbols)."]
      }.to_json,
      created_at: 2.hours.ago,
      updated_at: 2.hours.ago
    )

    @signal.update!(latest_price_at: Time.current)
    PriceSnapshot.create!(
      signal_recommendation: @signal,
      symbol: "NVDA",
      snapshot_at: Time.current,
      price: 106,
      provider: "twelvedata",
      fallback_used: false,
      quote_quality: "ok"
    )

    get today_signal_analysis_path

    assert_response :success
    assert_match "Saved analysis is out of date.", response.body
    assert_match "The scheduler will refresh recommendations using current pricing on the next analysis cycle.", response.body
    refute_match "Quote refresh relied heavily on fallback or stub data (1/1 symbols).", response.body
  end

  test "today page prefers most recently fetched snapshot metadata over older fallback snapshots" do
    @signal.update!(latest_price_at: Time.current)
    SignalAnalysis.create!(
      signal_recommendation: @signal,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "medium",
      ranking_score: 60,
      deterministic_score: 60,
      summary: "Watch for confirmation",
      good_reasons: ["Solid setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Track price action"].to_json,
      metadata: {}.to_json
    )

    PriceSnapshot.create!(
      signal_recommendation: @signal,
      symbol: "NVDA",
      snapshot_at: 1.minute.from_now,
      price: 106,
      provider: "stub",
      fallback_used: true,
      quote_quality: "fallback",
      created_at: 2.hours.ago,
      updated_at: 2.hours.ago
    )

    travel_to 5.minutes.ago do
      PriceSnapshot.create!(
        signal_recommendation: @signal,
        symbol: "NVDA",
        snapshot_at: Time.current,
        price: 107,
        provider: "twelvedata",
        fallback_used: false,
        quote_quality: "ok"
      )
    end

    get today_signal_analysis_path

    assert_response :success
    refute_match "Quote refresh warning:", response.body
    assert_match "Real quotes", response.body
    assert_match "100%", response.body
    assert_match "1/1", response.body
  end
end
