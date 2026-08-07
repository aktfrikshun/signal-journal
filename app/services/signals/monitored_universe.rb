module Signals
  class MonitoredUniverse
    def self.call(date: Date.current, limit: Signals::IntradayMonitorConfig.current.max_symbols)
      new(date:, limit:).call
    end

    def initialize(date:, limit:)
      @date = date
      @limit = limit
    end

    def call
      scope = SignalAnalysis
        .for_date(@date)
        .includes(:signal_recommendation)
        .joins(:signal_recommendation)
        .where(signal_recommendations: { id: Watchlist.active_signal_ids })
        .where(confidence: Signals::IntradayMonitorConfig.current.minimum_confidence_levels)

      primary_rows = scope
        .where(signal_analyses: { strategy_type: SignalRecommendation::STRATEGY_TYPES })
        .where(
          "signal_analyses.ranking_score >= ? OR signal_analyses.starter_candidate = ? OR signal_analyses.recommendation = ? OR signal_analyses.strategy_type IN (?)",
          45,
          true,
          SignalAnalysis.recommendations[:watch],
          %w[trend_compounder dividend_compounder theme_watchlist]
        )
        .ordered_for_surface
        .limit(@limit)
        .to_a

      recent_alert_symbols = SignalAlert.within_hours(24).where.not(symbol: nil).pluck(:symbol)
      extra_rows = if recent_alert_symbols.any?
        scope.joins(:signal_recommendation)
          .where(signal_recommendations: { symbol: recent_alert_symbols })
          .ordered_for_surface
          .to_a
      else
        []
      end

      (primary_rows + extra_rows).uniq(&:id).first(@limit)
    end
  end
end
