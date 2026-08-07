require "test_helper"

class MarketData::PriceRefreshServiceTest < ActiveSupport::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  test "refresh_stale selects up to 8 unique stale symbols with new signals first" do
    watchlist = Watchlist.create!(name: "Active", active: true)

    10.times do |index|
      signal = SignalRecommendation.create!(
        symbol: "NEW#{index}",
        source: "ChartingLens",
        recommendation_date: Date.current - index,
        status: "new"
      )
      watchlist.watchlist_memberships.create!(signal_recommendation: signal) if index < 8
    end

    watch_signal = SignalRecommendation.create!(
      symbol: "WATCH1",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "watching"
    )
    watchlist.watchlist_memberships.create!(signal_recommendation: watch_signal)

    fresh_signal = SignalRecommendation.create!(
      symbol: "FRESH1",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      last_price: 100,
      latest_price_at: Time.current
    )
    watchlist.watchlist_memberships.create!(signal_recommendation: fresh_signal)

    result = MarketData::PriceRefreshService.refresh_stale(limit: 8)

    assert_equal 8, result[:stale_symbols_selected].size
    assert_equal %w[NEW0 NEW1 NEW2 NEW3 NEW4 NEW5 NEW6 NEW7], result[:stale_symbols_selected]
    refute_includes result[:stale_symbols_selected], "WATCH1"
    refute_includes result[:stale_symbols_selected], "FRESH1"
  end

  test "refresh_symbol updates all recommendations sharing the symbol" do
    first = SignalRecommendation.create!(symbol: "MRVL", source: "ChartingLens", recommendation_date: Date.current, status: "new")
    second = SignalRecommendation.create!(symbol: "MRVL", source: "ChartingLens", recommendation_date: Date.current - 1, status: "watching")

    quote_fetcher_singleton = class << MarketData::QuoteFetcher; self; end
    original_fetch_many = MarketData::QuoteFetcher.method(:fetch_many)

    quote_fetcher_singleton.define_method(:fetch_many) do |symbols, provider_override: nil|
      {
        "MRVL" => {
          symbol: "MRVL",
          price: 87.91,
          day_high: 88.5,
          day_low: 86.7,
          volume: 123_456,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: false,
          quote_quality: "ok",
          warnings: []
        }
      }.slice(*symbols)
    end

    result = MarketData::PriceRefreshService.refresh_symbol("MRVL")

    assert_equal 2, result[:updated_symbols]
    assert_equal 2, PriceSnapshot.count
    assert_equal [87.91, 87.91], SignalRecommendation.where(symbol: "MRVL").order(:id).pluck(:last_price).map(&:to_f)
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
  end
end
