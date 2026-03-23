require "test_helper"

class RefreshTrackedPricesJobTest < ActiveSupport::TestCase
  test "creates PriceSnapshot records for tracked recommendations" do
    # Ensure clean state
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    SignalRecommendation.delete_all

    # Create test data
    tracked_rec = SignalRecommendation.create!(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new")
    untracked_rec = SignalRecommendation.create!(symbol: "MSFT", source: "Test", recommendation_date: Date.today, status: "closed")

    initial_snapshots = PriceSnapshot.count
    assert_equal 0, initial_snapshots

    with_env("MARKET_DATA_PROVIDER" => nil) do
      RefreshTrackedPricesJob.perform_now
    end

    # Should have created snapshot for tracked recommendation only
    assert_equal initial_snapshots + 1, PriceSnapshot.count

    snapshot = PriceSnapshot.last
    assert_equal tracked_rec, snapshot.signal_recommendation
    assert_equal "AAPL", snapshot.symbol
    assert_kind_of Numeric, snapshot.price
    assert snapshot.provider.present?
    assert_includes %w[ok fallback suspect warning], snapshot.quote_quality

    # Should have updated the recommendation
    tracked_rec.reload
    assert_kind_of Numeric, tracked_rec.last_price
    assert_kind_of Time, tracked_rec.latest_price_at
  end

  test "uses batch fetching and does not overwrite valid prices for failed symbols" do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    SignalRecommendation.delete_all

    success_rec = SignalRecommendation.create!(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new")
    failed_rec = SignalRecommendation.create!(
      symbol: "MSFT",
      source: "Test",
      recommendation_date: Date.today,
      status: "new",
      last_price: 321.45,
      latest_price_at: 1.day.ago
    )

    quote_fetcher_singleton = class << MarketData::QuoteFetcher; self; end
    original_fetch_many = MarketData::QuoteFetcher.method(:fetch_many)
    captured_symbols = []

    quote_fetcher_singleton.define_method(:fetch_many) do |symbols, provider_override: nil|
      captured_symbols << symbols
      {
        "AAPL" => {
          symbol: "AAPL",
          price: 222.11,
          day_high: 223.0,
          day_low: 220.5,
          volume: 100_000,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: false,
          quote_quality: "ok"
        },
        "MSFT" => {
          symbol: "MSFT",
          price: nil,
          day_high: nil,
          day_low: nil,
          volume: nil,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: true,
          quote_quality: "fallback",
          error: "invalid_symbol"
        }
      }
    end

    with_env("MARKET_DATA_PROVIDER" => nil) do
      RefreshTrackedPricesJob.perform_now
    end

    assert_equal 1, captured_symbols.size
    assert_equal %w[AAPL MSFT].sort, captured_symbols.first.sort
    assert_equal 1, PriceSnapshot.count
    assert_equal "AAPL", PriceSnapshot.last.symbol
    success_rec.reload
    failed_rec.reload
    assert_equal 222.11, success_rec.last_price.to_f
    assert_equal 321.45, failed_rec.last_price.to_f
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
  end

  test "handles recommendations with open trades" do
    # Ensure clean state
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all

    # Create recommendation with open trade (should be tracked even if status is closed)
    rec = SignalRecommendation.create!(symbol: "NVDA", source: "Test", recommendation_date: Date.today, status: "closed")
    trade = Trade.create!(signal_recommendation: rec, entry_price: 100.0, state: "open")

    initial_snapshots = PriceSnapshot.count
    assert_equal 0, initial_snapshots

    with_env("MARKET_DATA_PROVIDER" => nil) do
      RefreshTrackedPricesJob.perform_now
    end

    # Should have created snapshot despite closed status
    assert_equal initial_snapshots + 1, PriceSnapshot.count
    snapshot = PriceSnapshot.last
    assert_equal rec, snapshot.signal_recommendation
  end

  private

  def with_env(overrides)
    original = overrides.keys.index_with { |key| ENV[key] }
    overrides.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    original.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end
end
