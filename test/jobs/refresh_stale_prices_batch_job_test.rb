require "test_helper"

class RefreshStalePricesBatchJobTest < ActiveSupport::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  test "refreshes only still-stale symbols in the batch" do
    stale_rec = SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
    fresh_rec = SignalRecommendation.create!(
      symbol: "NVDA",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      last_price: 120.0,
      latest_price_at: Time.current
    )

    quote_fetcher_singleton = class << MarketData::QuoteFetcher; self; end
    original_fetch_many = MarketData::QuoteFetcher.method(:fetch_many)
    captured_symbols = []

    quote_fetcher_singleton.define_method(:fetch_many) do |symbols, provider_override: nil|
      captured_symbols << symbols
      {
        "MRVL" => {
          symbol: "MRVL",
          price: 87.91,
          day_high: 88.2,
          day_low: 86.7,
          volume: 123_456,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: false,
          quote_quality: "ok",
          warnings: []
        }
      }
    end

    result = RefreshStalePricesBatchJob.perform_now(symbols: %w[MRVL NVDA], date: Date.current)

    assert_equal [%w[MRVL]], captured_symbols
    assert_equal 1, result[:updated_symbols]
    assert_equal 1, PriceSnapshot.count
    assert_equal "MRVL", PriceSnapshot.last.symbol
    stale_rec.reload
    fresh_rec.reload
    assert_equal 87.91, stale_rec.last_price.to_f
    assert_equal 120.0, fresh_rec.last_price.to_f
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
  end
end
