require "test_helper"

module Operations
  class JobStatusQueryTest < ActiveSupport::TestCase
    setup do
      SystemHeartbeat.delete_all
    end

    test "builds rows with processed counts from heartbeat metadata" do
      SystemHeartbeat.record_success!(
        "market_pulse",
        at: Time.current,
        summary: "Pulse ok",
        metadata: {
          monitored_count: 18,
          analyses_run: 18,
          alert_count: 4,
          emails_sent: 1
        }
      )

      result = JobStatusQuery.call
      row = result.rows.find { |entry| entry[:key] == "market_pulse" }

      assert_equal "ok", row[:status]
      assert_equal 18, row[:symbols_processed]
      assert_equal 18, row[:analyses_run]
      assert_equal 4, row[:alerts_generated]
      assert_equal 1, row[:emails_sent]
    end

    test "returns idle rows when no heartbeat exists yet" do
      result = JobStatusQuery.call
      row = result.rows.find { |entry| entry[:key] == "price_refresh" }

      assert_equal "idle", row[:status]
      assert_nil row[:last_run_at]
      assert_nil row[:symbols_processed]
    end

    test "builds watchlist breakdown from the latest market pulse symbols" do
      focus = Watchlist.create!(name: "Focus", active: true)
      compounders = Watchlist.create!(name: "Compounders", active: true)
      pwr = SignalRecommendation.create!(symbol: "PWR", source: "ChartingLens", recommendation_date: Date.current, status: "new")
      etn = SignalRecommendation.create!(symbol: "ETN", source: "ChartingLens", recommendation_date: Date.current, status: "new")
      nee = SignalRecommendation.create!(symbol: "NEE", source: "Manual", recommendation_date: Date.current, status: "new")

      focus.watchlist_memberships.create!(signal_recommendation: pwr)
      focus.watchlist_memberships.create!(signal_recommendation: etn)
      compounders.watchlist_memberships.create!(signal_recommendation: nee)

      SystemHeartbeat.record_success!(
        "market_pulse",
        at: Time.current,
        summary: "Pulse ok",
        metadata: { monitored_symbols: %w[PWR NEE] }
      )

      result = JobStatusQuery.call
      focus_row = result.watchlist_breakdown.find { |row| row[:watchlist].name == "Focus" }
      compounder_row = result.watchlist_breakdown.find { |row| row[:watchlist].name == "Compounders" }

      assert_equal 1, focus_row[:processed_symbols]
      assert_equal ["PWR"], focus_row[:processed_symbol_list]
      assert_equal 1, compounder_row[:processed_symbols]
      assert_equal ["NEE"], compounder_row[:processed_symbol_list]
    end
  end
end
