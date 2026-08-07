require "test_helper"

class Signals::IntradayMonitorTest < ActiveSupport::TestCase
  setup do
    SystemHeartbeat.delete_all
    SystemNotification.delete_all
    SignalAlert.delete_all
    SignalIntradayState.delete_all
    SignalAnalysis.delete_all
    WatchlistMembership.delete_all
    Watchlist.delete_all
    SignalRecommendation.delete_all
  end

  test "monitor refreshes prices persists states generates alerts and records heartbeats" do
    watchlist = Watchlist.create!(name: "Monitor", active: true)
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
      last_price: 108,
      latest_price_at: 10.minutes.ago
    )
    analysis = SignalAnalysis.create!(
      signal_recommendation: recommendation,
      analysis_date: Date.current,
      source: "rules",
      strategy_type: "breakout_trade",
      recommendation: "watch",
      confidence: "high",
      deterministic_score: 80,
      ranking_score: 80,
      starter_candidate: true,
      entry_timing: "early",
      summary: "Starter candidate",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: { quote_quality: "ok" }.to_json
    )
    watchlist.watchlist_memberships.create!(signal_recommendation: recommendation)
    SignalIntradayState.create!(
      signal_recommendation: recommendation,
      signal_analysis: analysis,
      symbol: "EXE",
      last_price: 108,
      last_checked_at: 10.minutes.ago,
      last_entry_timing: "early",
      last_recommendation: "watch",
      last_score: 80
    )

    service_singleton = class << MarketData::PriceRefreshService; self; end
    dispatcher_singleton = class << Signals::DispatchNotificationsJob; self; end
    original_refresh = MarketData::PriceRefreshService.method(:refresh_recommendations)
    original_dispatch = Signals::DispatchNotificationsJob.method(:perform_now)
    service_singleton.define_method(:refresh_recommendations) do |recommendations|
      recommendations.each { |rec| rec.update!(last_price: 112, latest_price_at: Time.current) }
      { updated_symbols: recommendations.size, quote_quality_summary: { status: "ok" } }
    end
    dispatcher_singleton.define_method(:perform_now) do |alert_ids: [], notification_ids: []|
      { notifications_created: alert_ids.size + notification_ids.size, emails_sent: 0 }
    end

    result = Signals::IntradayMonitor.call(now: Time.find_zone("America/New_York").parse("2026-04-08 10:05"), force_analysis: false)

    assert_equal 1, result[:monitored_count]
    assert_equal 1, SignalIntradayState.count
    assert_includes SignalAlert.pluck(:alert_type), "breakout_confirmed"
    assert_equal "ok", SystemHeartbeat.find_by(key: "market_pulse").status
    assert_equal "ok", SystemHeartbeat.find_by(key: "price_refresh").status
  ensure
    service_singleton.define_method(:refresh_recommendations, original_refresh)
    dispatcher_singleton.define_method(:perform_now, original_dispatch)
  end
end
