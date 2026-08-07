require "test_helper"

class MarketData::QuoteQualityCheckerTest < ActiveSupport::TestCase
  def build_signal(symbol:, entry: 10, target: 12, stop: 9, last_price: 10.5)
    SignalRecommendation.new(
      symbol: symbol,
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      chartinglens_entry_price: entry,
      target_price: target,
      stop_loss_price: stop,
      last_price: last_price
    )
  end

  test "flags repeated identical prices across many symbols" do
    recommendations = 6.times.map { |index| build_signal(symbol: "SYM#{index}") }
    quote_results = recommendations.map do |recommendation|
      {
        symbol: recommendation.symbol,
        price: 100.12,
        provider: "stub",
        fallback_used: false,
        quote_quality: "ok"
      }
    end

    summary = MarketData::QuoteQualityChecker.check(recommendations: recommendations, quote_results: quote_results)

    assert_equal "suspect", summary[:status]
    assert_equal 6, summary[:repeated_price_groups]["100.12"].size
    assert_includes summary[:suspicious_symbols], "SYM0"
  end

  test "flags fallback heavy batches" do
    recommendations = 4.times.map { |index| build_signal(symbol: "FALL#{index}") }
    quote_results = recommendations.map.with_index do |recommendation, index|
      {
        symbol: recommendation.symbol,
        price: 11 + index,
        provider: index < 3 ? "stub" : "alpha_vantage",
        fallback_used: index < 3,
        quote_quality: index < 3 ? "fallback" : "ok"
      }
    end

    summary = MarketData::QuoteQualityChecker.check(recommendations: recommendations, quote_results: quote_results)

    assert_equal "warning", summary[:status]
    assert_equal 3, summary[:fallback_count]
    assert_equal 1, summary[:real_quote_count]
    assert_equal({ "alpha_vantage" => 1, "stub" => 3 }, summary[:provider_counts])
    assert_match "degraded data", summary[:warnings].join(" ")
  end

  test "reports stale and missing quotes explicitly" do
    recommendations = [build_signal(symbol: "STALE1"), build_signal(symbol: "MISS1")]
    quote_results = [
      { symbol: "STALE1", latest_price: 10.5, provider: "stored_last_price", fallback_used: true, quote_quality: "stale", status: "stale" },
      { symbol: "MISS1", latest_price: nil, provider: "unresolved", fallback_used: false, quote_quality: "missing", status: "missing" }
    ]

    summary = MarketData::QuoteQualityChecker.check(recommendations: recommendations, quote_results: quote_results)

    assert_equal 1, summary[:stale_count]
    assert_equal 1, summary[:missing_count]
    assert_equal "warning", summary[:status]
  end

  test "flags quote values that are wildly inconsistent with the signal" do
    recommendation = build_signal(symbol: "ABSI", entry: 2.5, target: 3.0, stop: 2.2, last_price: 2.6)
    quote_results = [{
      symbol: "ABSI",
      price: 125.0,
      provider: "stub",
      fallback_used: false,
      quote_quality: "ok"
    }]

    summary = MarketData::QuoteQualityChecker.check(recommendations: [recommendation], quote_results: quote_results)

    assert_equal "suspect", summary[:status]
    assert_includes summary[:suspicious_symbols], "ABSI"
    assert_match "far above the signal target", summary[:per_symbol]["ABSI"][:warnings].join(" ")
  end
end
