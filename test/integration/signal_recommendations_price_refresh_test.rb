require "test_helper"

class SignalRecommendationsPriceRefreshTest < ActionDispatch::IntegrationTest
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all

    @signal = SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
  end

  test "manual fetch latest pricing updates the symbol and redirects back" do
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

    post fetch_latest_price_signal_recommendation_path(@signal)

    assert_redirected_to signal_recommendation_path(@signal)
    @signal.reload
    assert_equal 87.91, @signal.last_price.to_f
    assert_equal 1, PriceSnapshot.count
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
  end
end
