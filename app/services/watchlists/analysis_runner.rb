module Watchlists
  class AnalysisRunner
    Result = Struct.new(:watchlist, :analyses, :signals_count, :quote_quality_summary, keyword_init: true)

    def self.call(watchlist:, analysis_date: Date.current)
      new(watchlist:, analysis_date:).call
    end

    def initialize(watchlist:, analysis_date:)
      @watchlist = watchlist
      @analysis_date = analysis_date
    end

    def call
      recommendations = @watchlist.signals_scope.includes(:trade, :price_snapshots).order(:symbol).to_a
      return Result.new(watchlist: @watchlist, analyses: [], signals_count: 0, quote_quality_summary: empty_quote_quality_summary) if recommendations.empty?

      quote_quality_summary = build_quote_quality_summary(recommendations)
      analyzed_signals = Signals::RecommendationAnalyzer.analyze(
        recommendations: recommendations,
        quote_quality_summary: quote_quality_summary
      )
      analyses = Signals::AnalysisPersistence.persist!(
        analyzed_signals: analyzed_signals,
        analysis_date: @analysis_date
      )

      @watchlist.update!(last_analysis_run_at: Time.current)

      Result.new(
        watchlist: @watchlist,
        analyses: analyses,
        signals_count: recommendations.size,
        quote_quality_summary: quote_quality_summary
      )
    end

    private

    def build_quote_quality_summary(recommendations)
      quote_results = recommendations.map do |recommendation|
        latest_snapshot = recommendation.price_snapshots.max_by(&:created_at)
        {
          symbol: recommendation.symbol,
          price: recommendation.last_price,
          provider: latest_snapshot&.provider,
          fallback_used: latest_snapshot&.fallback_used || false,
          quote_quality: latest_snapshot&.quote_quality || inferred_quote_quality(recommendation),
          as_of: recommendation.latest_price_at,
          warnings: []
        }
      end

      MarketData::QuoteQualityChecker.check(recommendations: recommendations, quote_results: quote_results)
    end

    def inferred_quote_quality(recommendation)
      latest_snapshot = recommendation.price_snapshots.max_by(&:created_at)
      return "fallback" if latest_snapshot&.fallback_used || latest_snapshot&.provider.to_s == "stub" || latest_snapshot&.quote_quality.to_s == "fallback"
      return "warning" if recommendation.latest_price_at.blank? || recommendation.latest_price_at.to_date < Date.current

      "ok"
    end

    def empty_quote_quality_summary
      { status: "ok", warnings: [], per_symbol: {} }
    end
  end
end
