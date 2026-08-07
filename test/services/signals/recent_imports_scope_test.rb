require "test_helper"

module Signals
  class RecentImportsScopeTest < ActiveSupport::TestCase
    setup do
      WatchlistMembership.delete_all
      Watchlist.delete_all
      SignalRecommendation.delete_all
    end

    test "returns recent non-manual watchlisted recommendations" do
      watchlist = Watchlist.create!(name: "Focus", active: true)
      recent = SignalRecommendation.create!(symbol: "PWR", source: "ChartingLens", recommendation_date: Date.current, status: "new", created_at: 2.hours.ago)
      old = SignalRecommendation.create!(symbol: "ETN", source: "ChartingLens", recommendation_date: Date.current, status: "new", created_at: 2.days.ago)
      manual = SignalRecommendation.create!(symbol: "NEE", source: "Manual", recommendation_date: Date.current, status: "new", created_at: 1.hour.ago)

      watchlist.watchlist_memberships.create!(signal_recommendation: recent)
      watchlist.watchlist_memberships.create!(signal_recommendation: old)
      watchlist.watchlist_memberships.create!(signal_recommendation: manual)

      recommendations = RecentImportsScope.recommendations(window: 12.hours)

      assert_equal ["PWR"], recommendations.map(&:symbol)
    end
  end
end
