require "test_helper"

class Signals::MomentumBreakoutAnalyzerTest < ActiveSupport::TestCase
  setup do
    @sequence = 0
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  def build_signal(attributes = {})
    @sequence += 1
    SignalRecommendation.create!(
      {
        symbol: "ABSI#{@sequence}",
        source: "MomentumTest#{@sequence}",
        recommendation_date: Date.current,
        status: "new",
        chartinglens_entry_price: 10,
        target_price: 15,
        stop_loss_price: 9,
        support_price: 10.2,
        resistance_price: 12,
        last_price: 11.8
      }.merge(attributes)
    )
  end

  def candles(closes)
    closes.each_with_index.map do |close, index|
      {
        timestamp: (Date.current - (closes.length - index).days).to_time,
        close: close.to_f,
        high: (close + 1).to_f,
        low: (close - 1).to_f,
        open: (close - 0.5).to_f,
        volume: 1_000 + index
      }
    end
  end

  test "calculates constructive momentum score from daily candles" do
    result = Signals::MomentumBreakoutAnalyzer.analyze(
      recommendation: build_signal(last_price: 14),
      time_series: { provider: "twelvedata", candles: candles((1..30).map { |n| 8 + (n * 0.2) }) }
    )

    assert_operator result[:momentum_score], :>=, 20
    assert_includes result[:momentum_notes].join(" "), "10-day average"
  end

  test "penalizes overextended breakout conditions" do
    result = Signals::MomentumBreakoutAnalyzer.analyze(
      recommendation: build_signal(last_price: 14.5, target_price: 15, resistance_price: 12),
      time_series: { provider: "twelvedata", candles: candles((1..30).map { |n| 9 + (n * 0.25) }) }
    )

    assert_operator result[:breakout_score], :<, 20
    assert_includes result[:breakout_notes].join(" "), "too close to target"
  end

  test "returns nil momentum score when candle history is unavailable" do
    result = Signals::MomentumBreakoutAnalyzer.analyze(
      recommendation: build_signal,
      time_series: { provider: "twelvedata", candles: candles([10, 10.2, 10.4]) }
    )

    assert_nil result[:momentum_score]
    assert_includes result[:momentum_notes].join(" "), "limited"
  end
end
