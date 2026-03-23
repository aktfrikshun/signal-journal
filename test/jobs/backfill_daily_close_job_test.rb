require "test_helper"

class BackfillDailyCloseJobTest < ActiveSupport::TestCase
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
      BackfillDailyCloseJob.perform_now
    end

    # Should have created snapshot for tracked recommendation only
    assert_equal initial_snapshots + 1, PriceSnapshot.count

    snapshot = PriceSnapshot.last
    assert_equal tracked_rec, snapshot.signal_recommendation
    assert_equal "AAPL", snapshot.symbol
    assert_kind_of Numeric, snapshot.price

    # Should have updated the recommendation
    tracked_rec.reload
    assert_kind_of Numeric, tracked_rec.last_price
    assert_kind_of Time, tracked_rec.latest_price_at
  end

  test "uses batch fetching and skips failed symbols" do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    SignalRecommendation.delete_all

    success_rec = SignalRecommendation.create!(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new")
    failed_rec = SignalRecommendation.create!(symbol: "MSFT", source: "Test", recommendation_date: Date.today, status: "new", last_price: 310.0, latest_price_at: 1.day.ago)

    quote_fetcher_singleton = class << MarketData::QuoteFetcher; self; end
    original_fetch_many = MarketData::QuoteFetcher.method(:fetch_many)

    quote_fetcher_singleton.define_method(:fetch_many) do |symbols, provider_override: nil|
      {
        "AAPL" => {
          symbol: "AAPL",
          price: 224.55,
          day_high: 226.0,
          day_low: 223.5,
          volume: 99_000,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: false,
          quote_quality: "ok"
        },
        "MSFT" => {
          symbol: "MSFT",
          price: nil,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: true,
          quote_quality: "fallback",
          error: "invalid_symbol"
        }
      }
    end

    BackfillDailyCloseJob.perform_now

    assert_equal 1, PriceSnapshot.count
    success_rec.reload
    failed_rec.reload
    assert_equal 224.55, success_rec.last_price.to_f
    assert_equal 310.0, failed_rec.last_price.to_f
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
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
