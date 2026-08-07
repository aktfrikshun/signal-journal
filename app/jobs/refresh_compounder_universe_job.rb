class RefreshCompounderUniverseJob < ApplicationJob
  queue_as :default

  def perform(date: Date.current)
    sync_result = Signals::CompounderUniverseSync.call(date: date)
    recommendations = sync_result[:recommendations]
    price_result = MarketData::PriceRefreshService.refresh_recommendations(recommendations)
    enrichment_result = MarketData::CompounderEnrichmentService.call(recommendations: recommendations)
    analyses = Signals::RecommendationAnalyzer.analyze(
      recommendations: recommendations.map(&:reload),
      quote_quality_summary: price_result[:quote_quality_summary]
    )
    Signals::AnalysisPersistence.persist!(analyzed_signals: analyses, analysis_date: date)

    {
      synced_count: sync_result[:synced_count],
      price_updates: price_result[:updated_symbols],
      enriched_count: enrichment_result[:updated_count],
      analyzed_count: analyses.size
    }
  end
end
