require "test_helper"

module Signals
  class RefreshRecentImportsJobTest < ActiveJob::TestCase
    setup do
      SystemHeartbeat.delete_all
      WatchlistMembership.delete_all
      Watchlist.delete_all
      SignalRecommendation.delete_all
      SignalAnalysis.delete_all
      SignalAlert.delete_all
      SystemNotification.delete_all
    end

    test "records heartbeat summary for refreshed recent imports" do
      watchlist = Watchlist.create!(name: "Focus", active: true)
      recommendation = SignalRecommendation.create!(symbol: "PWR", source: "ChartingLens", recommendation_date: Date.current, status: "new", created_at: 1.hour.ago)
      watchlist.watchlist_memberships.create!(signal_recommendation: recommendation)

      price_result = { updated_symbols: 1, quote_quality_summary: { status: "ok", warnings: [], per_symbol: {} } }
      analyzed_signals = [{ signal_recommendation_id: recommendation.id, source: "rules", strategy_type: "breakout_trade", recommendation: "watch", confidence: "medium", deterministic_score: 60, ranking_score: 60, summary: "Refreshed", good_reasons: [], bad_reasons: [], what_to_watch: [], metadata: {} }]

      analysis = SignalAnalysis.new(
        signal_recommendation: recommendation,
        analysis_date: Date.current,
        source: "rules",
        strategy_type: "breakout_trade",
        recommendation: "watch",
        confidence: "medium",
        deterministic_score: 60,
        ranking_score: 60,
        summary: "Refreshed",
        good_reasons: [].to_json,
        bad_reasons: [].to_json,
        what_to_watch: [].to_json,
        metadata: {}.to_json
      )

      price_refresh_singleton = class << MarketData::PriceRefreshService; self; end
      analyzer_singleton = class << Signals::RecommendationAnalyzer; self; end
      persistence_singleton = class << Signals::AnalysisPersistence; self; end
      alert_generator_singleton = class << Signals::AlertGenerator; self; end

      original_refresh = MarketData::PriceRefreshService.method(:refresh_recommendations)
      original_analyze = Signals::RecommendationAnalyzer.method(:analyze)
      original_persist = Signals::AnalysisPersistence.method(:persist!)
      original_call = Signals::AlertGenerator.method(:call)

      begin
        price_refresh_singleton.define_method(:refresh_recommendations) { |_recommendations| price_result }
        analyzer_singleton.define_method(:analyze) { |recommendations:, quote_quality_summary:| analyzed_signals }
        persistence_singleton.define_method(:persist!) { |analyzed_signals:, analysis_date:, enqueue_alerts:| [analysis] }
        alert_generator_singleton.define_method(:call) { |current_analyses:, triggered_at: Time.current| [] }

        Signals::RefreshRecentImportsJob.perform_now

        heartbeat = SystemHeartbeat.find_by!(key: "manual_recent_imports_refresh")
        assert_equal "ok", heartbeat.status
        assert_equal 1, heartbeat.metadata_json["recent_import_count"]
        assert_equal 1, heartbeat.metadata_json["updated_symbols"]
        assert_equal 1, heartbeat.metadata_json["analyzed_count"]
      ensure
        price_refresh_singleton.define_method(:refresh_recommendations, original_refresh)
        analyzer_singleton.define_method(:analyze, original_analyze)
        persistence_singleton.define_method(:persist!, original_persist)
        alert_generator_singleton.define_method(:call, original_call)
      end
    end
  end
end
