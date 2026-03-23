class ReviewController < ApplicationController
  def index
    @acted_vs_skipped = {
      acted: SignalRecommendation.joins(:trade).distinct.count,
      skipped: SignalRecommendation.left_joins(:trade).where(trades: { id: nil }).count
    }

    @best_skipped_ideas = SignalRecommendation.left_joins(:trade)
      .where(trades: { id: nil })
      .select { |rec| rec.paper_return_pct.present? && rec.paper_return_pct > 0 }
      .sort_by { |rec| -rec.paper_return_pct }
      .first(5)

    @worst_trades = Trade.joins(:signal_recommendation)
      .where.not(signal_recommendations: { last_price: nil })
      .select { |trade| trade.unrealized_result_pct.present? }
      .sort_by { |trade| trade.unrealized_result_pct }
      .first(5)

    @best_trades = Trade.joins(:signal_recommendation)
      .where.not(signal_recommendations: { last_price: nil })
      .select { |trade| trade.unrealized_result_pct.present? }
      .sort_by { |trade| -trade.unrealized_result_pct }
      .first(5)

    @open_trade_summary = Trade.state_open.includes(:signal_recommendation)
      .map do |trade|
        {
          trade: trade,
          unrealized_pct: trade.unrealized_result_pct
        }
      end

    @recommendations_needing_attention = SignalRecommendation.active.select(&:needs_decision?)
  end
end
