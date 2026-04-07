require "test_helper"

class SignalRecommendationTest < ActiveSupport::TestCase
  test "symbol is normalized to uppercase before validation" do
    rec = SignalRecommendation.new(symbol: "aapl", source: "Test", recommendation_date: Date.today)
    rec.valid?
    assert_equal "AAPL", rec.symbol
  end

  test "valid status values work" do
    rec = SignalRecommendation.new(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new")
    assert rec.valid?
  end

  test "defaults strategy and theme fields for new records" do
    rec = SignalRecommendation.new(symbol: "AAPL", source: "Manual", recommendation_date: Date.today)
    rec.valid?

    assert_equal "breakout_trade", rec.strategy_type
    assert_equal "general", rec.theme
    assert_equal "unknown", rec.sub_theme
  end

  test "rejects invalid strategy_type" do
    rec = SignalRecommendation.new(symbol: "AAPL", source: "Manual", recommendation_date: Date.today, strategy_type: "swing_magic")

    assert_not rec.valid?
    assert_includes rec.errors[:strategy_type], "is not included in the list"
  end

  test "derives strategy_group without changing strategy_type" do
    breakout = SignalRecommendation.new(symbol: "AAPL", source: "Manual", recommendation_date: Date.today, strategy_type: "breakout_trade")
    compounder = SignalRecommendation.new(symbol: "PWR", source: "Manual", recommendation_date: Date.today, strategy_type: "trend_compounder")

    assert_equal "trade_setup", breakout.strategy_group
    assert_equal "compounder", compounder.strategy_group
    assert_equal "breakout_trade", breakout.strategy_type
    assert_equal "trend_compounder", compounder.strategy_type
  end

  test "rejects invalid theme" do
    rec = SignalRecommendation.new(symbol: "AAPL", source: "Manual", recommendation_date: Date.today, theme: "moonshot")

    assert_not rec.valid?
    assert_includes rec.errors[:theme], "is not included in the list"
  end

  test "decision inclusion validation allows nil" do
    rec = SignalRecommendation.new(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new", decision: nil)
    assert rec.valid?

    rec.decision = "buy"
    assert rec.valid?
  end

  test "paper_return_pct returns percentage when prices are present" do
    rec = SignalRecommendation.new(
      symbol: "AAPL",
      source: "Test",
      recommendation_date: Date.today,
      status: "new",
      chartinglens_entry_price: 100.0,
      last_price: 110.0
    )
    assert_equal 10.0, rec.paper_return_pct
  end

  test "paper_return_pct returns nil when entry price is missing" do
    rec = SignalRecommendation.new(
      symbol: "AAPL",
      source: "Test",
      recommendation_date: Date.today,
      status: "new",
      last_price: 110.0
    )
    assert_nil rec.paper_return_pct
  end

  test "paper_return_pct returns nil when last price is missing" do
    rec = SignalRecommendation.new(
      symbol: "AAPL",
      source: "Test",
      recommendation_date: Date.today,
      status: "new",
      chartinglens_entry_price: 100.0
    )
    assert_nil rec.paper_return_pct
  end

  test "needs_decision? returns true when decision is nil" do
    rec = SignalRecommendation.new(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new", decision: nil)
    assert rec.needs_decision?
  end

  test "needs_decision? returns false when decision is present" do
    rec = SignalRecommendation.new(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new", decision: "buy")
    assert_not rec.needs_decision?
  end

  test "tracked scope includes active recommendations and those with open trades" do
    # Create test data
    active_rec = SignalRecommendation.create!(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new")
    closed_rec = SignalRecommendation.create!(symbol: "MSFT", source: "Test", recommendation_date: Date.today, status: "closed")
    rec_with_open_trade = SignalRecommendation.create!(symbol: "NVDA", source: "Test", recommendation_date: Date.today, status: "closed")
    open_trade = Trade.create!(signal_recommendation: rec_with_open_trade, entry_price: 100.0, state: "open")

    tracked = SignalRecommendation.tracked
    assert_includes tracked, active_rec
    assert_not_includes tracked, closed_rec
    assert_includes tracked, rec_with_open_trade
  end

  test "by_strategy_group filters using derived grouping" do
    breakout = SignalRecommendation.create!(symbol: "NVDA", source: "Test", recommendation_date: Date.today, status: "new", strategy_type: "breakout_trade")
    trend = SignalRecommendation.create!(symbol: "PWR", source: "Test", recommendation_date: Date.today, status: "new", strategy_type: "trend_compounder")
    dividend = SignalRecommendation.create!(symbol: "NEE", source: "Test", recommendation_date: Date.today, status: "new", strategy_type: "dividend_compounder")

    assert_equal ["NVDA"], SignalRecommendation.by_strategy_group("trade_setup").order(:symbol).pluck(:symbol)
    assert_equal ["NEE", "PWR"], SignalRecommendation.by_strategy_group("compounder").order(:symbol).pluck(:symbol)
  end

  test "max_gain_seen_pct uses the highest tracked snapshot after recommendation date" do
    rec = SignalRecommendation.create!(
      symbol: "PWR",
      source: "Manual",
      recommendation_date: Date.today,
      status: "new",
      chartinglens_entry_price: 100.0,
      last_price: 108.0
    )

    PriceSnapshot.create!(signal_recommendation: rec, symbol: "PWR", snapshot_at: Time.current, price: 103.0)
    PriceSnapshot.create!(signal_recommendation: rec, symbol: "PWR", snapshot_at: 1.day.from_now, price: 115.0)
    PriceSnapshot.create!(signal_recommendation: rec, symbol: "PWR", snapshot_at: 2.days.from_now, price: 109.0)

    assert_equal 15.0, rec.max_gain_seen_pct.round(2).to_f
  end

  test "max_gain_seen_pct uses chartinglens entry price as the denominator" do
    rec = SignalRecommendation.create!(
      symbol: "LPL",
      source: "ChartingLens",
      recommendation_date: Date.today,
      status: "new",
      chartinglens_entry_price: 10.0,
      last_price: 14.0
    )

    PriceSnapshot.create!(signal_recommendation: rec, symbol: "LPL", snapshot_at: Time.current, price: 1.5)
    PriceSnapshot.create!(signal_recommendation: rec, symbol: "LPL", snapshot_at: 1.day.from_now, price: 20.0)

    assert_equal 100.0, rec.max_gain_seen_pct.round(2).to_f
  end

  test "not_acted_on? is false when a trade exists" do
    rec = SignalRecommendation.create!(symbol: "AAPL", source: "Manual", recommendation_date: Date.today, status: "new")
    Trade.create!(signal_recommendation: rec, entry_price: 100, state: "open")

    assert_not rec.not_acted_on?
  end
end
