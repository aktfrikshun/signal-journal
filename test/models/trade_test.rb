require "test_helper"

class TradeTest < ActiveSupport::TestCase
  test "unrealized_result_pct returns percentage when prices are present" do
    rec = SignalRecommendation.create!(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new", last_price: 110.0)
    trade = Trade.new(signal_recommendation: rec, entry_price: 100.0)
    assert_equal 10.0, trade.unrealized_result_pct
  end

  test "unrealized_result_pct returns nil when entry price is missing" do
    rec = SignalRecommendation.create!(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new", last_price: 110.0)
    trade = Trade.new(signal_recommendation: rec)
    assert_nil trade.unrealized_result_pct
  end

  test "unrealized_result_pct returns nil when recommendation last price is missing" do
    rec = SignalRecommendation.create!(symbol: "AAPL", source: "Test", recommendation_date: Date.today, status: "new")
    trade = Trade.new(signal_recommendation: rec, entry_price: 100.0)
    assert_nil trade.unrealized_result_pct
  end
end