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
end