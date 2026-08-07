require "test_helper"

class TradesFlowTest < ActionDispatch::IntegrationTest
  setup do
    TradeFill.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all

    @signal = SignalRecommendation.create!(
      symbol: "PWR",
      source: "Manual",
      recommendation_date: Date.current,
      status: "new",
      strategy_type: "trend_compounder",
      last_price: 312.45,
      latest_price_at: Time.current
    )

    @trade = Trade.create!(
      signal_recommendation: @signal,
      state: "open",
      broker: "Paper",
      opened_at: Time.current,
      entry_price: 300.0
    )

    @trade.trade_fills.create!(
      fill_type: "buy",
      quantity: 10,
      price: 300.0,
      filled_at: Time.current
    )
  end

  test "index renders styled trade ledger" do
    get trades_path

    assert_response :success
    assert_match "Trade Ledger", response.body
    assert_match "data-controller=\"ag-grid-table\"", response.body
    assert_match "PWR", response.body
  end

  test "show renders fills table and actions" do
    get trade_path(@trade)

    assert_response :success
    assert_match "Trade Fills", response.body
    assert_match "Close Trade", response.body
    assert_match "data-controller=\"ag-grid-table\"", response.body
  end
end
