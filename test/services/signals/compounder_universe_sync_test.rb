require "test_helper"

class Signals::CompounderUniverseSyncTest < ActiveSupport::TestCase
  setup do
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  test "syncs active universe entries into signal recommendations for the date" do
    result = Signals::CompounderUniverseSync.call(date: Date.current)

    assert_operator result[:synced_count], :>=, 5
    pwr = SignalRecommendation.find_by!(symbol: "PWR", recommendation_date: Date.current, source: "ThemeWatch")
    assert_equal "trend_compounder", pwr.strategy_type
    assert_equal "grid_infrastructure", pwr.theme
    assert_equal "transmission", pwr.sub_theme
    assert_equal "Industrials", pwr.sector
    assert_match "Grid hardening", pwr.thesis
  end
end
