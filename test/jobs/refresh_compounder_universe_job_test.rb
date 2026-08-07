require "test_helper"

class RefreshCompounderUniverseJobTest < ActiveSupport::TestCase
  test "orchestrates compounder sync enrichment analysis and persistence" do
    sync_singleton = class << Signals::CompounderUniverseSync; self; end
    price_singleton = class << MarketData::PriceRefreshService; self; end
    enrichment_singleton = class << MarketData::CompounderEnrichmentService; self; end
    analyzer_singleton = class << Signals::RecommendationAnalyzer; self; end
    persistence_singleton = class << Signals::AnalysisPersistence; self; end

    recommendation = SignalRecommendation.create!(
      symbol: "PWR",
      source: "ThemeWatch",
      recommendation_date: Date.current,
      status: "watching",
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      sub_theme: "transmission"
    )

    original_sync = Signals::CompounderUniverseSync.method(:call)
    original_price = MarketData::PriceRefreshService.method(:refresh_recommendations)
    original_enrichment = MarketData::CompounderEnrichmentService.method(:call)
    original_analyze = Signals::RecommendationAnalyzer.method(:analyze)
    original_persist = Signals::AnalysisPersistence.method(:persist!)

    captured = {}

    sync_singleton.define_method(:call) do |date:|
      captured[:sync_date] = date
      { synced_count: 1, recommendations: [recommendation] }
    end
    price_singleton.define_method(:refresh_recommendations) do |recommendations|
      captured[:price_symbols] = recommendations.map(&:symbol)
      { updated_symbols: 1, quote_quality_summary: { status: "ok", warnings: [], per_symbol: {} } }
    end
    enrichment_singleton.define_method(:call) do |recommendations:, **_kwargs|
      captured[:enrichment_symbols] = recommendations.map(&:symbol)
      { updated_count: 1 }
    end
    analyzer_singleton.define_method(:analyze) do |recommendations:, quote_quality_summary:, **_kwargs|
      captured[:analysis_symbols] = recommendations.map(&:symbol)
      captured[:quote_status] = quote_quality_summary[:status]
      [{ signal_recommendation_id: recommendation.id }]
    end
    persistence_singleton.define_method(:persist!) do |analyzed_signals:, analysis_date:|
      captured[:persist_count] = analyzed_signals.size
      captured[:analysis_date] = analysis_date
      true
    end

    result = RefreshCompounderUniverseJob.perform_now(date: Date.current)

    assert_equal Date.current, captured[:sync_date]
    assert_equal ["PWR"], captured[:price_symbols]
    assert_equal ["PWR"], captured[:enrichment_symbols]
    assert_equal ["PWR"], captured[:analysis_symbols]
    assert_equal "ok", captured[:quote_status]
    assert_equal 1, captured[:persist_count]
    assert_equal Date.current, captured[:analysis_date]
    assert_equal 1, result[:analyzed_count]
  ensure
    sync_singleton.define_method(:call, original_sync)
    price_singleton.define_method(:refresh_recommendations, original_price)
    enrichment_singleton.define_method(:call, original_enrichment)
    analyzer_singleton.define_method(:analyze, original_analyze)
    persistence_singleton.define_method(:persist!, original_persist)
  end
end
