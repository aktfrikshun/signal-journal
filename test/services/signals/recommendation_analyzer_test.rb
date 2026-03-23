require "test_helper"

class Signals::RecommendationAnalyzerTest < ActiveSupport::TestCase
  class FakeTimeSeriesFetcher
    def initialize(payloads = {})
      @payloads = payloads
    end

    def fetch(symbol)
      @payloads.fetch(symbol.to_s.upcase) do
        { symbol: symbol.to_s.upcase, provider: "test", candles: [], unavailable_reason: "missing_fixture" }
      end
    end
  end

  setup do
    @sequence = 0
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  def create_signal(attributes = {})
    @sequence += 1
    SignalRecommendation.create!(
      {
        symbol: "NVDA#{@sequence}",
        source: "AnalyzerTest#{@sequence}",
        recommendation_date: Date.current,
        status: "new",
        entry_score: 86,
        win_rate: 62,
        analyst_upside: 24,
        chartinglens_entry_price: 100,
        target_price: 130,
        stop_loss_price: 90,
        support_price: 96,
        resistance_price: 110,
        last_price: 108,
        latest_price_at: Time.current
      }.merge(attributes)
    )
  end

  def bullish_time_series(symbol, closes:)
    {
      symbol: symbol,
      provider: "twelvedata",
      candles: closes.each_with_index.map do |close, index|
        {
          timestamp: (Date.current - (closes.length - index).days).to_time,
          close: close.to_f,
          high: (close + 1).to_f,
          low: (close - 1).to_f,
          open: (close - 0.5).to_f,
          volume: 100_000 + index
        }
      end,
      unavailable_reason: nil
    }
  end

  test "buy_now requires score, momentum, breakout, and clean quote gates" do
    signal = create_signal(
      symbol: "EXE",
      resistance_price: 118,
      last_price: 119,
      target_price: 155,
      stop_loss_price: 110
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "EXE" => bullish_time_series("EXE", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "buy_now", result[:recommendation]
    assert result[:buy_now_eligible]
    assert_operator result[:deterministic_score], :>=, 70
    assert_operator result[:momentum_score], :>=, 20
    assert_operator result[:breakout_score], :>=, 20
  end

  test "strong setup stays watch without momentum confirmation" do
    signal = create_signal(symbol: "MRVL", resistance_price: 118, last_price: 108)
    fetcher = FakeTimeSeriesFetcher.new(
      "MRVL" => bullish_time_series("MRVL", closes: [110] * 25)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "watch", result[:recommendation]
    assert_not result[:buy_now_eligible]
    assert_includes result[:bad_reasons].join(" "), "Momentum confirmation is still missing"
  end

  test "does not recommend buy_now when open trade already exists" do
    signal = create_signal(symbol: "MSFT")
    Trade.create!(signal_recommendation: signal, entry_price: 105, state: "open")
    fetcher = FakeTimeSeriesFetcher.new(
      "MSFT" => bullish_time_series("MSFT", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal.reload],
      time_series_fetcher: fetcher
    ).first

    assert_equal true, result[:has_open_trade]
    assert_not_equal "buy_now", result[:recommendation]
    assert_includes result[:bad_reasons], "An open trade already exists for this setup"
  end

  test "incomplete rows never become buy_now" do
    signal = create_signal(symbol: "AMD", target_price: nil, stop_loss_price: nil)
    fetcher = FakeTimeSeriesFetcher.new(
      "AMD" => bullish_time_series("AMD", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_not result[:buy_now_eligible]
    assert_not_equal "buy_now", result[:recommendation]
    assert_includes result[:missing_fields], "target"
    assert_includes result[:missing_fields], "stop"
  end

  test "rows too close to target do not become buy_now" do
    signal = create_signal(symbol: "NTAP", last_price: 127, target_price: 130, resistance_price: 120)
    fetcher = FakeTimeSeriesFetcher.new(
      "NTAP" => bullish_time_series("NTAP", closes: (100..129).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_not result[:buy_now_eligible]
    assert_not_equal "buy_now", result[:recommendation]
    assert_includes result[:bad_reasons].join(" "), "too close to the target"
  end

  test "fallback quote rows do not become buy_now" do
    signal = create_signal(symbol: "ORBS")
    fetcher = FakeTimeSeriesFetcher.new(
      "ORBS" => bullish_time_series("ORBS", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      quote_quality_summary: {
        status: "warning",
        warnings: ["fallback"],
        per_symbol: {
          "ORBS" => { status: "fallback", provider: "twelvedata", fallback_used: true, warnings: ["fallback"] }
        }
      },
      time_series_fetcher: fetcher
    ).first

    assert_not result[:buy_now_eligible]
    assert_equal "watch", result[:recommendation]
    assert_includes result[:bad_reasons], "Quote uses fallback data"
  end
end
