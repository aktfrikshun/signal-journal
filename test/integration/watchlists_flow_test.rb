require "test_helper"

class WatchlistsFlowTest < ActionDispatch::IntegrationTest
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    WatchlistMembership.delete_all
    Watchlist.delete_all
    SignalRecommendation.delete_all
  end

  test "watchlist CRUD and membership management works" do
    post watchlists_path, params: {
      watchlist: {
        name: "Power Compounders",
        description: "Core long-duration names",
        strategy_mode: "compounder",
        theme: "power_demand",
        active: true
      }
    }

    watchlist = Watchlist.order(:id).last
    assert_redirected_to watchlist_path(watchlist)
    follow_redirect!
    assert_match "Power Compounders", response.body

    signal = SignalRecommendation.create!(
      symbol: "CEG",
      source: "Manual",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "trend_compounder"
    )

    post watchlist_memberships_path, params: {
      watchlist_membership: {
        watchlist_id: watchlist.id,
        signal_recommendation_id: signal.id
      }
    }

    assert_redirected_to watchlist_path(watchlist)
    follow_redirect!
    assert_match "CEG", response.body

    membership = WatchlistMembership.find_by!(watchlist: watchlist, signal_recommendation: signal)
    delete watchlist_membership_path(membership)

    assert_redirected_to watchlist_path(watchlist)
    follow_redirect!
    refute_match %r{href="/signal_recommendations/#{signal.id}">CEG</a>}, response.body
  end

  test "manually re-adding to the ChartingLens watchlist clears the auto-add exclusion" do
    signal = SignalRecommendation.create!(
      symbol: "PWR",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
    watchlist = Watchlist.find_by!(name: "ChartingLens")
    membership = WatchlistMembership.find_by!(watchlist: watchlist, signal_recommendation: signal)

    delete watchlist_membership_path(membership)

    assert watchlist.watchlist_symbol_exclusions.exists?(symbol: "PWR")

    post watchlist_memberships_path, params: {
      watchlist_membership: {
        watchlist_id: watchlist.id,
        signal_recommendation_id: signal.id
      }
    }

    assert_redirected_to watchlist_path(watchlist)
    assert WatchlistMembership.find_by(watchlist: watchlist, signal_recommendation: signal)
    refute watchlist.watchlist_symbol_exclusions.exists?(symbol: "PWR")
  end

  test "adding a manual symbol creates a lightweight manual signal" do
    watchlist = Watchlist.create!(name: "Manual Adds", active: true, strategy_mode: "compounder", theme: "power_demand")

    assert_difference("SignalRecommendation.count", 1) do
      post watchlist_memberships_path, params: {
        watchlist_membership: {
          watchlist_id: watchlist.id,
          symbol: "NEE"
        }
      }
    end

    signal = SignalRecommendation.find_by!(symbol: "NEE", source: "Manual")
    assert_equal "trend_compounder", signal.strategy_type
    assert_equal "power_demand", signal.theme
    assert_equal 1, watchlist.watchlist_memberships.count
  end

  test "watchlist refresh prices only targets member symbols" do
    watchlist = Watchlist.create!(name: "Focus", active: true)
    member = SignalRecommendation.create!(symbol: "PWR", source: "ChartingLens", recommendation_date: Date.current, status: "new")
    outsider = SignalRecommendation.create!(symbol: "NVDA", source: "ChartingLens", recommendation_date: Date.current, status: "new")
    watchlist.watchlist_memberships.create!(signal_recommendation: member)

    quote_fetcher_singleton = class << MarketData::QuoteFetcher; self; end
    original_fetch_many = MarketData::QuoteFetcher.method(:fetch_many)
    captured_symbols = []

    quote_fetcher_singleton.define_method(:fetch_many) do |symbols, provider_override: nil|
      captured_symbols << symbols
      {
        "PWR" => {
          symbol: "PWR",
          price: 301.25,
          day_high: 302.0,
          day_low: 299.0,
          volume: 1_000_000,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: false,
          quote_quality: "ok",
          warnings: []
        }
      }.slice(*symbols)
    end

    post refresh_prices_watchlist_path(watchlist)

    assert_redirected_to watchlist_path(watchlist)
    assert_equal [%w[PWR]], captured_symbols
    assert_equal 301.25, member.reload.last_price.to_f
    assert_nil outsider.reload.last_price
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
  end

  test "watchlist analysis only analyzes member signals and renders buy hold sell mapping" do
    watchlist = Watchlist.create!(name: "Tactical", active: true, strategy_mode: "mixed")
    buy_signal = SignalRecommendation.create!(
      symbol: "EXE",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "breakout_trade",
      entry_score: 84,
      win_rate: 58,
      analyst_upside: 21,
      chartinglens_entry_price: 100,
      target_price: 125,
      stop_loss_price: 92,
      support_price: 97,
      resistance_price: 104,
      last_price: 105,
      latest_price_at: Time.current
    )
    outsider = SignalRecommendation.create!(
      symbol: "META",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "breakout_trade",
      last_price: 600,
      latest_price_at: Time.current
    )
    watchlist.watchlist_memberships.create!(signal_recommendation: buy_signal)

    original_enabled = ENV["ANALYSIS_AI_ENABLED"]
    ENV["ANALYSIS_AI_ENABLED"] = "false"

    post analyze_watchlist_path(watchlist)

    assert_redirected_to analysis_watchlist_path(watchlist)
    assert SignalAnalysis.find_by(signal_recommendation: buy_signal)
    assert_nil SignalAnalysis.find_by(signal_recommendation: outsider)

    hold_signal = SignalRecommendation.create!(symbol: "ETN", source: "Manual", recommendation_date: Date.current, status: "new", strategy_type: "breakout_trade")
    sell_signal = SignalRecommendation.create!(symbol: "XYZ", source: "Manual", recommendation_date: Date.current, status: "new", strategy_type: "breakout_trade")
    watchlist.watchlist_memberships.create!(signal_recommendation: hold_signal)
    watchlist.watchlist_memberships.create!(signal_recommendation: sell_signal)

    SignalAnalysis.create!(
      signal_recommendation: hold_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 60,
      ranking_score: 60,
      summary: "Hold setup",
      good_reasons: ["Still constructive"].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
    SignalAnalysis.create!(
      signal_recommendation: sell_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "skip",
      confidence: "low",
      deterministic_score: 35,
      ranking_score: 35,
      summary: "Avoid",
      good_reasons: [].to_json,
      bad_reasons: ["Weak edge"].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "warning" }.to_json
    )

    get analysis_watchlist_path(watchlist)

    assert_response :success
    assert_match "Watchlist Recommendations", response.body
    assert_match "Buy", response.body
    assert_match "Hold", response.body
    assert_match "Sell", response.body
  ensure
    ENV["ANALYSIS_AI_ENABLED"] = original_enabled
  end

  test "watchlist detail ranks members by recommendation strength and score" do
    watchlist = Watchlist.create!(name: "Ranked", active: true, strategy_mode: "mixed")
    buy_signal = SignalRecommendation.create!(symbol: "AAA", source: "ChartingLens", recommendation_date: Date.current, status: "new", strategy_type: "breakout_trade", last_price: 101, latest_price_at: Time.current)
    hold_signal = SignalRecommendation.create!(symbol: "BBB", source: "ChartingLens", recommendation_date: Date.current, status: "new", strategy_type: "breakout_trade", last_price: 88, latest_price_at: Time.current)
    unscored_signal = SignalRecommendation.create!(symbol: "CCC", source: "ChartingLens", recommendation_date: Date.current, status: "new", strategy_type: "breakout_trade")

    watchlist.watchlist_memberships.create!(signal_recommendation: buy_signal)
    watchlist.watchlist_memberships.create!(signal_recommendation: hold_signal)
    watchlist.watchlist_memberships.create!(signal_recommendation: unscored_signal)

    SignalAnalysis.create!(
      signal_recommendation: buy_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "buy_now",
      confidence: "high",
      deterministic_score: 88,
      ranking_score: 88,
      summary: "High conviction setup",
      good_reasons: ["Breakout confirmed"].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
    SignalAnalysis.create!(
      signal_recommendation: hold_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 63,
      ranking_score: 63,
      summary: "Needs confirmation",
      good_reasons: ["Starter candidate"].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "fallback" }.to_json
    )

    get watchlist_path(watchlist)

    assert_response :success
    assert_match "System Recommendation", response.body
    assert_match "Buy", response.body
    assert_match "Hold", response.body
    assert_match "Not analyzed yet", response.body
    assert_operator response.body.index("AAA"), :<, response.body.index("BBB")
    assert_operator response.body.index("BBB"), :<, response.body.index("CCC")
  end

  test "watchlist index shows top candidate preview and recommendation mix" do
    watchlist = Watchlist.create!(name: "Preview", active: true, strategy_mode: "mixed")
    lead_signal = SignalRecommendation.create!(symbol: "LEAD", source: "ChartingLens", recommendation_date: Date.current, status: "new", strategy_type: "breakout_trade")
    lag_signal = SignalRecommendation.create!(symbol: "LAG", source: "ChartingLens", recommendation_date: Date.current, status: "new", strategy_type: "breakout_trade")

    watchlist.watchlist_memberships.create!(signal_recommendation: lead_signal)
    watchlist.watchlist_memberships.create!(signal_recommendation: lag_signal)

    SignalAnalysis.create!(
      signal_recommendation: lead_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "buy_now",
      confidence: "high",
      deterministic_score: 90,
      ranking_score: 90,
      summary: "Leader",
      good_reasons: ["Strong setup"].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
    SignalAnalysis.create!(
      signal_recommendation: lag_signal,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 61,
      ranking_score: 61,
      summary: "Secondary",
      good_reasons: ["Needs confirmation"].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "fallback" }.to_json
    )

    get watchlists_path

    assert_response :success
    assert_match "Top Candidate", response.body
    assert_match "Recommendation Mix", response.body
    assert_match "LEAD", response.body
    assert_match "Buy 1 · Hold 1 · Sell 0", response.body
    assert_match "Last Price Refresh", response.body
    assert_match "Last Analysis", response.body
    refute_match "Refresh Prices", response.body
    refute_match ">Analyze<", response.body
  end
end
