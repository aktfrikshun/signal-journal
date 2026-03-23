module Signals
  class MomentumBreakoutAnalyzer
    MOMENTUM_BUY_NOW_THRESHOLD = 20
    BREAKOUT_BUY_NOW_THRESHOLD = 20

    def self.analyze(recommendation:, time_series:)
      new(recommendation: recommendation, time_series: time_series).analyze
    end

    def initialize(recommendation:, time_series:)
      @recommendation = recommendation
      @time_series = time_series || {}
      @candles = Array(@time_series[:candles])
    end

    def analyze
      momentum = compute_momentum
      breakout = compute_breakout

      {
        momentum_score: momentum[:score],
        breakout_score: breakout[:score],
        momentum_notes: momentum[:notes],
        breakout_notes: breakout[:notes],
        momentum_flags: momentum[:flags],
        breakout_flags: breakout[:flags],
        time_series_source: @time_series[:provider],
        time_series_unavailable_reason: @time_series[:unavailable_reason]
      }
    end

    private

    def compute_momentum
      notes = []
      flags = []
      current_price = @recommendation.last_price&.to_f
      entry_price = @recommendation.chartinglens_entry_price&.to_f

      unless enough_candles_for_momentum?
        notes << "Momentum data is limited; recent daily history was not available."
        return { score: nil, notes: notes, flags: flags }
      end

      score = 0
      closes = @candles.map { |c| c[:close].to_f }
      sma10 = simple_moving_average(closes, 10)
      sma20 = simple_moving_average(closes, 20)
      rsi14 = relative_strength_index(closes, 14)
      macd_positive = macd_positive?(closes)

      if current_price.present? && sma10.present? && current_price > sma10
        score += 15
        notes << "Price is above the 10-day average."
        flags << "Momentum positive"
      else
        notes << "Price is not above the 10-day average."
      end

      if current_price.present? && sma20.present? && current_price > sma20
        score += 10
        notes << "Price is above the 20-day average."
      else
        notes << "Price is not above the 20-day average."
      end

      if rsi14.present? && rsi14.between?(50, 70)
        score += 10
        notes << "RSI is in a constructive range (#{rsi14.round(1)})."
      elsif rsi14.present? && rsi14 > 75
        score -= 10
        notes << "RSI looks overextended at #{rsi14.round(1)}."
        flags << "Overextended"
      elsif rsi14.present?
        notes << "RSI is not yet in a strong confirmation range (#{rsi14.round(1)})."
      end

      if macd_positive
        score += 5
        notes << "MACD trend is positive."
      else
        notes << "MACD trend is not clearly positive yet."
      end

      if current_price.present? && entry_price.present? && current_price < (entry_price * 0.95)
        score -= 10
        notes << "Price is materially below the suggested entry."
      end

      { score: score.clamp(0, 40), notes: notes, flags: flags.uniq }
    end

    def compute_breakout
      notes = []
      flags = []
      current_price = @recommendation.last_price&.to_f
      entry_price = @recommendation.chartinglens_entry_price&.to_f
      target_price = @recommendation.target_price&.to_f
      stop_price = @recommendation.stop_loss_price&.to_f
      support_price = @recommendation.support_price&.to_f
      resistance_price = @recommendation.resistance_price&.to_f
      reward_risk_ratio = reward_risk_ratio(current_price, target_price, stop_price)
      upside_pct = percentage_change(target_price, current_price)

      return { score: nil, notes: ["Breakout readiness is unavailable without a current price."], flags: flags } if current_price.blank?

      score = 0

      if resistance_price.present?
        resistance_distance_pct = ((resistance_price - current_price) / current_price) * 100
        if resistance_distance_pct.between?(0, 2) && !too_extended?(upside_pct)
          score += 15
          notes << "Price is pressing close to resistance."
          flags << "Near breakout"
        elsif current_price > resistance_price && reward_risk_ratio.present? && reward_risk_ratio >= 2.0
          score += 20
          notes << "Price is already above resistance and still has room to run."
          flags << "Breakout confirmed"
        else
          notes << "Resistance has not been challenged decisively yet."
        end
      end

      if in_early_setup?(current_price, entry_price, target_price)
        score += 10
        notes << "Price is still in the early part of the setup."
      end

      if too_extended?(upside_pct)
        score -= 15
        notes << "Price is already too close to target."
        flags << "Overextended"
      end

      if support_price.present? && current_price < support_price
        score -= 20
        notes << "Price is below support."
      end

      if stop_price.present? && current_price <= stop_price
        score -= 20
        notes << "Price is already below the stop."
      elsif downside_room_pct(current_price, stop_price).present? && downside_room_pct(current_price, stop_price) < 2
        notes << "Price is too close to the stop to justify immediate action."
        flags << "Too close to stop"
      end

      { score: score.clamp(0, 40), notes: notes.uniq, flags: flags.uniq }
    end

    def enough_candles_for_momentum?
      @candles.size >= 20
    end

    def simple_moving_average(closes, period)
      return if closes.size < period

      closes.last(period).sum / period
    end

    def relative_strength_index(closes, period)
      return if closes.size <= period

      gains = []
      losses = []

      closes.last(period + 1).each_cons(2) do |previous, current|
        change = current - previous
        gains << [change, 0].max
        losses << [-change, 0].max
      end

      avg_gain = gains.sum / period
      avg_loss = losses.sum / period
      return 100 if avg_loss.zero?

      rs = avg_gain / avg_loss
      100 - (100 / (1 + rs))
    end

    def macd_positive?(closes)
      return false if closes.size < 26

      ema12 = exponential_moving_average(closes, 12)
      ema26 = exponential_moving_average(closes, 26)
      return false if ema12.blank? || ema26.blank?

      ema12 > ema26
    end

    def exponential_moving_average(closes, period)
      return if closes.size < period

      multiplier = 2.0 / (period + 1)
      closes.each_with_index.reduce(nil) do |ema, (price, index)|
        if index < period - 1
          ema
        elsif index == period - 1
          closes.first(period).sum / period.to_f
        else
          ((price - ema) * multiplier) + ema
        end
      end
    end

    def in_early_setup?(current_price, entry_price, target_price)
      return false if current_price.blank? || entry_price.blank? || target_price.blank?

      midpoint = entry_price + ((target_price - entry_price) / 2.0)
      current_price >= entry_price && current_price <= midpoint
    end

    def too_extended?(upside_pct)
      upside_pct.present? && upside_pct <= 5
    end

    def downside_room_pct(current_price, stop_price)
      return if current_price.blank? || stop_price.blank? || current_price.zero?

      ((current_price - stop_price) / current_price) * 100
    end

    def reward_risk_ratio(current_price, target_price, stop_price)
      upside = percentage_change(target_price, current_price)
      downside = downside_room_pct(current_price, stop_price)
      return if upside.blank? || downside.blank? || downside <= 0

      upside / downside
    end

    def percentage_change(high_value, low_value)
      return if high_value.blank? || low_value.blank? || low_value.zero?

      ((high_value - low_value) / low_value) * 100
    end
  end
end
