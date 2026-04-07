module Dashboard
  class OverviewQuery
    DEFAULT_ANALYSIS_LIMIT = 5

    Result = Struct.new(
      :filters,
      :analysis_date,
      :analysis_run_at,
      :latest_price_update_at,
      :pricing_refresh,
      :chloe_summary,
      :top_opportunities,
      :tactical_trade_setups,
      :compounder_leaders,
      :theme_leadership,
      :full_signal_rows,
      :total_signals,
      keyword_init: true
    )

    def self.call(filters: {}, queue_stats: nil)
      new(filters:, queue_stats:).call
    end

    def initialize(filters:, queue_stats: nil)
      @filters = filters.to_h.symbolize_keys
      @queue_stats = queue_stats
      @analysis_date = parse_date(@filters[:analysis_date]) || Date.current
    end

    def call
      analyses = filtered_analyses_scope
      rows = analyses.to_a
      recommendations = filtered_recommendations_scope
      brief_builder = Signals::ChloeBriefBuilder.new(analyses: rows)
      structured_payload = brief_builder.structured_payload

      Result.new(
        filters: normalized_filters,
        analysis_date: @analysis_date,
        analysis_run_at: analyses.maximum(:updated_at),
        latest_price_update_at: recommendations.maximum(:latest_price_at),
        pricing_refresh: {
          last_price_refresh_at: PriceSnapshot.maximum(:created_at),
          stale_symbols_remaining: MarketData::PriceRefreshService.stale_symbol_scope(date: @analysis_date).distinct.count(:symbol),
          queue_stats: @queue_stats
        },
        chloe_summary: brief_builder.summary,
        top_opportunities: structured_payload[:top_opportunities],
        tactical_trade_setups: analyses.elite_trade_setups.limit(DEFAULT_ANALYSIS_LIMIT).to_a,
        compounder_leaders: analyses.elite_compounders.limit(DEFAULT_ANALYSIS_LIMIT).to_a,
        theme_leadership: theme_leadership_rows(analyses),
        full_signal_rows: analyses.ordered_for_surface.to_a,
        total_signals: rows.size
      )
    end

    private

    def normalized_filters
      {
        analysis_date: @analysis_date,
        strategy_group: @filters[:strategy_group].presence,
        strategy_type: @filters[:strategy_type].presence,
        theme: @filters[:theme].presence,
        source: @filters[:source].presence
      }
    end

    def filtered_analyses_scope
      scope = SignalAnalysis.for_date(@analysis_date).includes(:signal_recommendation)
      scope = scope.by_strategy_group(@filters[:strategy_group]) if @filters[:strategy_group].present?
      scope = scope.where(strategy_type: @filters[:strategy_type]) if @filters[:strategy_type].present?
      scope = scope.where(theme: @filters[:theme]) if @filters[:theme].present?
      scope = scope.joins(:signal_recommendation).where(signal_recommendations: { source: @filters[:source] }) if @filters[:source].present?
      scope
    end

    def filtered_recommendations_scope
      SignalRecommendation
        .joins(:signal_analyses)
        .merge(filtered_analyses_scope)
        .distinct
    end

    def theme_leadership_rows(analyses)
      analyses
        .except(:includes, :preload, :eager_load)
        .where.not(theme: [nil, "general"])
        .group("signal_analyses.theme")
        .select("signal_analyses.theme AS theme, COUNT(signal_analyses.id) AS signals_count, AVG(signal_analyses.ranking_score) AS average_ranking_score, MAX(signal_analyses.ranking_score) AS top_ranking_score")
        .order(Arel.sql("COUNT(*) DESC, AVG(ranking_score) DESC, theme ASC"))
        .limit(DEFAULT_ANALYSIS_LIMIT)
        .map do |row|
          {
            theme: row.theme,
            signals_count: row.attributes["signals_count"].to_i,
            average_ranking_score: row.attributes["average_ranking_score"].to_f.round(1),
            top_ranking_score: row.attributes["top_ranking_score"].to_f.round(1)
          }
        end
    end

    def parse_date(value)
      return value if value.is_a?(Date)
      return if value.blank?

      Date.parse(value.to_s)
    rescue ArgumentError
      nil
    end
  end
end
