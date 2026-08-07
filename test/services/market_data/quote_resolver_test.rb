require "test_helper"

class MarketData::QuoteResolverTest < ActiveSupport::TestCase
  class FakeFetcher
    def initialize(payload)
      @payload = payload
    end

    def fetch_many(_symbols)
      @payload
    end
  end

  setup do
    PriceSnapshot.delete_all
    SignalRecommendation.delete_all
  end

  test "resolves real quote successfully" do
    recommendation = create_recommendation(symbol: "PWR")
    results = MarketData::QuoteResolver.resolve_many(
      recommendations: [recommendation],
      fetcher: FakeFetcher.new(
        "PWR" => {
          symbol: "PWR",
          price: 312.5,
          day_high: 314.0,
          day_low: 308.9,
          volume: 123_000,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: false,
          quote_quality: "ok",
          warnings: []
        }
      )
    )

    assert_equal "real", results.first[:status]
    assert_equal 312.5, results.first[:latest_price].to_f
  end

  test "uses stored last price as stale fallback when live quote is missing" do
    recommendation = create_recommendation(symbol: "NEE", last_price: 71.2, latest_price_at: 2.days.ago)
    results = MarketData::QuoteResolver.resolve_many(
      recommendations: [recommendation],
      fetcher: FakeFetcher.new(
        "NEE" => {
          symbol: "NEE",
          price: nil,
          provider: "twelvedata",
          fallback_used: true,
          quote_quality: "fallback",
          error: "missing_price",
          warnings: []
        }
      )
    )

    assert_equal "stale", results.first[:status]
    assert_equal 71.2, results.first[:latest_price].to_f
  end

  test "returns missing when neither live nor stored price exists" do
    recommendation = create_recommendation(symbol: "CEG", last_price: nil, latest_price_at: nil)
    results = MarketData::QuoteResolver.resolve_many(
      recommendations: [recommendation],
      fetcher: FakeFetcher.new(
        "CEG" => {
          symbol: "CEG",
          price: nil,
          provider: "twelvedata",
          fallback_used: true,
          quote_quality: "fallback",
          error: "invalid_symbol",
          warnings: []
        }
      )
    )

    assert_equal "missing", results.first[:status]
    assert_nil results.first[:latest_price]
  end

  private

  def create_recommendation(symbol:, last_price: 70, latest_price_at: Time.current)
    SignalRecommendation.create!(
      symbol: symbol,
      source: "Manual",
      recommendation_date: Date.current,
      status: "watching",
      strategy_type: "trend_compounder",
      last_price: last_price,
      latest_price_at: latest_price_at
    )
  end
end
