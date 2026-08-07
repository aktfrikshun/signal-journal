module Signals
  class IntradayStateEvaluator
    def self.call(analysis:, previous_state:, minimum_price_move_pct:)
      new(analysis:, previous_state:, minimum_price_move_pct:).call
    end

    def initialize(analysis:, previous_state:, minimum_price_move_pct:)
      @analysis = analysis
      @previous_state = previous_state
      @minimum_price_move_pct = minimum_price_move_pct
    end

    def call
      current_price = recommendation.last_price.to_d
      return empty_result if current_price.zero?

      current_timing = derive_entry_timing(current_price)
      current_recommendation = derive_recommendation(current_price, current_timing)
      price_move_pct = price_move_pct(current_price)
      events = []

      if breakout_crossed?(current_price)
        events << build_event(
          alert_type: "breakout_confirmed",
          category: "trade_setup",
          severity: "high",
          message: "#{recommendation.symbol} crossed its breakout level intraday.",
          metadata: { breakout_level: recommendation.resistance_price, price_move_pct: price_move_pct }
        )
      end

      if compounder_pullback_improved?(current_timing)
        events << build_event(
          alert_type: "pullback_to_optimal_entry",
          category: "compounder",
          severity: analysis.high_confidence? ? "high" : "medium",
          message: "#{recommendation.symbol} moved into a cleaner compounder pullback zone intraday.",
          metadata: { current_timing: current_timing, price_move_pct: price_move_pct }
        )
      end

      if previous_state&.last_entry_timing != "late" && current_timing == "late"
        events << build_event(
          alert_type: "became_late_entry",
          category: "risk",
          severity: "high",
          message: "#{recommendation.symbol} became extended intraday and now looks like a late entry.",
          metadata: { previous_timing: previous_state&.last_entry_timing, current_timing: current_timing }
        )
      end

      if support_violated?(current_price)
        events << build_event(
          alert_type: "support_violation",
          category: "risk",
          severity: "high",
          message: "#{recommendation.symbol} violated support or stop intraday.",
          metadata: { support_price: recommendation.support_price, stop_loss_price: recommendation.stop_loss_price }
        )
      end

      if price_move_pct.abs >= @minimum_price_move_pct
        events << build_event(
          alert_type: "rapid_momentum_shift",
          category: "ranking",
          severity: price_move_pct.positive? ? "medium" : "low",
          message: "#{recommendation.symbol} moved #{price_move_pct.round(1)}% since the last intraday check.",
          metadata: { price_move_pct: price_move_pct.round(2) }
        )
      end

      {
        state_attributes: {
          signal_recommendation: recommendation,
          signal_analysis: analysis,
          symbol: recommendation.symbol,
          last_price: current_price,
          last_checked_at: Time.current,
          last_entry_timing: current_timing,
          last_recommendation: current_recommendation,
          last_score: analysis.ranking_score,
          metadata: {
            price_move_pct: price_move_pct.round(2),
            strategy_type: analysis.strategy_type,
            confidence: analysis.confidence
          }.to_json
        },
        events: events.uniq { |event| event[:alert_type] }
      }
    end

    private

    attr_reader :analysis, :previous_state

    delegate :signal_recommendation, to: :analysis, prefix: false

    def recommendation
      analysis.signal_recommendation
    end

    def derive_entry_timing(current_price)
      if analysis.strategy_group == "trade_setup"
        return "late" if near_target?(current_price) || overextended_trade?(current_price)
        return "optimal" if breakout_triggered?(current_price)
        return "early" if analysis.starter_candidate? || analysis.watch_recommendation?
      else
        return "late" if overextended_compounder?(current_price)
        return "optimal" if pullback_ready?(current_price)
        return "early"
      end

      analysis.entry_timing.presence || "early"
    end

    def derive_recommendation(current_price, current_timing)
      if analysis.strategy_group == "trade_setup"
        return "skip" if support_violated?(current_price) || current_timing == "late"
        return "buy_now" if breakout_triggered?(current_price) && current_timing == "optimal"
        return "watch"
      end

      return "skip" if support_violated?(current_price)
      return "watch" if current_timing.in?(%w[early optimal])

      analysis.recommendation
    end

    def breakout_triggered?(current_price)
      recommendation.resistance_price.present? && current_price >= recommendation.resistance_price.to_d
    end

    def breakout_crossed?(current_price)
      return false unless analysis.strategy_group == "trade_setup"
      return false unless breakout_triggered?(current_price)

      previous_price = previous_state&.last_price.to_d
      previous_price.positive? && recommendation.resistance_price.present? && previous_price < recommendation.resistance_price.to_d
    end

    def compounder_pullback_improved?(current_timing)
      return false unless analysis.strategy_group == "compounder"

      previous_state&.last_entry_timing != "optimal" && current_timing == "optimal"
    end

    def support_violated?(current_price)
      support_broken = recommendation.support_price.present? && current_price < recommendation.support_price.to_d
      stop_broken = recommendation.stop_loss_price.present? && current_price < recommendation.stop_loss_price.to_d
      support_broken || stop_broken
    end

    def near_target?(current_price)
      return false if recommendation.target_price.blank?

      current_price >= recommendation.target_price.to_d * BigDecimal("0.98")
    end

    def overextended_trade?(current_price)
      return false if recommendation.target_price.present?
      return false if recommendation.resistance_price.blank?

      current_price >= recommendation.resistance_price.to_d * BigDecimal("1.08")
    end

    def pullback_ready?(current_price)
      return true if recommendation.support_price.present? && current_price <= recommendation.support_price.to_d * BigDecimal("1.02")

      reference = recommendation.chartinglens_entry_price.to_d
      reference.positive? && current_price <= reference * BigDecimal("1.03")
    end

    def overextended_compounder?(current_price)
      reference = recommendation.chartinglens_entry_price.to_d
      reference.positive? && current_price >= reference * BigDecimal("1.08")
    end

    def price_move_pct(current_price)
      previous_price = previous_state&.last_price.to_d
      return 0.0 unless previous_price.positive?

      (((current_price - previous_price) / previous_price) * 100).to_f
    end

    def build_event(alert_type:, category:, severity:, message:, metadata:)
      {
        alert_type: alert_type,
        category: category,
        severity: severity,
        message: message,
        metadata: metadata
      }
    end

    def empty_result
      {
        state_attributes: {
          signal_recommendation: recommendation,
          signal_analysis: analysis,
          symbol: recommendation.symbol,
          last_price: recommendation.last_price,
          last_checked_at: Time.current,
          last_entry_timing: analysis.entry_timing,
          last_recommendation: analysis.recommendation,
          last_score: analysis.ranking_score,
          metadata: {}.to_json
        },
        events: []
      }
    end
  end
end
