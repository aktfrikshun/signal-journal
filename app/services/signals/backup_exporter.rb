module Signals
  class BackupExporter
    def self.export(scope: SignalRecommendation.order(:recommendation_date, :symbol))
      recommendations = scope.includes(:trade, :signal_analyses, :price_snapshots)

      {
        exported_at: Time.current.iso8601,
        signal_count: recommendations.size,
        signals: recommendations.map { |recommendation| serialize_recommendation(recommendation) }
      }
    end

    def self.serialize_recommendation(recommendation)
      {
        id: recommendation.id,
        symbol: recommendation.symbol,
        source: recommendation.source,
        recommendation_date: recommendation.recommendation_date,
        status: recommendation.status,
        decision: recommendation.decision,
        held_days: recommendation.held_days,
        entry_score: recommendation.entry_score,
        win_rate: recommendation.win_rate,
        analyst_upside: recommendation.analyst_upside,
        chartinglens_entry_price: recommendation.chartinglens_entry_price,
        target_price: recommendation.target_price,
        stop_loss_price: recommendation.stop_loss_price,
        support_price: recommendation.support_price,
        resistance_price: recommendation.resistance_price,
        last_price: recommendation.last_price,
        latest_price_at: recommendation.latest_price_at,
        created_at: recommendation.created_at,
        updated_at: recommendation.updated_at,
        latest_analysis: serialize_analysis(recommendation.signal_analyses.order(analysis_date: :desc, updated_at: :desc).first),
        trade: serialize_trade(recommendation.trade),
        latest_price_snapshot: serialize_snapshot(recommendation.price_snapshots.order(created_at: :desc).first)
      }
    end

    def self.serialize_analysis(analysis)
      return nil if analysis.blank?

      {
        analysis_date: analysis.analysis_date,
        recommendation: analysis.recommendation,
        confidence: analysis.confidence,
        deterministic_score: analysis.deterministic_score,
        momentum_score: analysis.momentum_score,
        breakout_score: analysis.breakout_score,
        summary: analysis.summary
      }
    end

    def self.serialize_trade(trade)
      return nil if trade.blank?

      {
        id: trade.id,
        state: trade.state,
        entry_price: trade.entry_price,
        stop_price: trade.stop_price,
        target_price: trade.target_price,
        opened_at: trade.opened_at,
        closed_at: trade.closed_at
      }
    end

    def self.serialize_snapshot(snapshot)
      return nil if snapshot.blank?

      {
        snapshot_at: snapshot.snapshot_at,
        price: snapshot.price,
        provider: snapshot.provider,
        quote_quality: snapshot.quote_quality,
        fallback_used: snapshot.fallback_used
      }
    end
  end
end
