require "test_helper"

class SignalRecommendationsFilteringTest < ActionDispatch::IntegrationTest
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all

    SignalRecommendation.create!(
      symbol: "PWR",
      source: "ThemeWatch",
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      recommendation_date: Date.current,
      status: "new"
    )

    SignalRecommendation.create!(
      symbol: "NVDA",
      source: "ChartingLens",
      strategy_type: "breakout_trade",
      theme: "general",
      recommendation_date: Date.current,
      status: "new"
    )
  end

  test "index filters by strategy type and theme" do
    get signal_recommendations_path(strategy_type: "trend_compounder", theme: "grid_infrastructure")

    assert_response :success
    assert_match "PWR", response.body
    refute_match "NVDA", response.body
  end

  test "index filters by derived strategy group" do
    get signal_recommendations_path(strategy_group: "trade_setup")

    assert_response :success
    assert_match %r{href="/signal_recommendations/\d+">NVDA</a>}, response.body
    refute_match %r{href="/signal_recommendations/\d+">PWR</a>}, response.body
    assert_match "Trade setup", response.body
    assert_match "data-controller=\"ag-grid-table\"", response.body
    assert_match "Signal Table", response.body
  end
end
