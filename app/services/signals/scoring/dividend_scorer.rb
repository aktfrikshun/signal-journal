module Signals
  module Scoring
    # Dividend-compounder ranking extends the trend score with payout quality.
    # Yield and dividend-growth attributes add to the total, while yield-trap and
    # broken-trend conditions apply conservative penalties.
    class DividendScorer
      def initialize(recommendation:, missing_fields:, quote_flags:, trend:, theme_score:)
        @recommendation = recommendation
        @missing_fields = missing_fields
        @quote_flags = quote_flags
        @trend = trend
        @theme_score = theme_score
      end

      def scorecard
        ScoreCard.new
          .add(:dividend_yield, dividend_yield_component)
          .add(:dividend_growth, dividend_growth_component)
          .add(:dividend_growth_quality_bonus, dividend_growth_quality_bonus_component)
          .add(:positive_trend, @trend[:positive_trend] ? 10 : 0)
          .add(:above_50_day, @trend[:above_50] ? 10 : 0)
          .add(:yield_trap_penalty, @trend[:yield_trap] ? -20 : 0)
          .add(:trend_break_penalty, (@trend[:trend_broken] || @trend[:erratic]) ? -15 : 0)
          .add(:quote_quality, quote_quality_component)
          .add(:missing_fields_penalty, @missing_fields.any? ? -5 : 0)
          .add(:theme_alignment_bonus, [@theme_score, 20].min)
      end

      private

      def dividend_yield_component
        @recommendation.dividend_yield.to_d >= 2.0 ? 15 : 0
      end

      def dividend_growth_component
        @recommendation.dividend_growth_years.to_i >= 10 ? 15 : 0
      end

      def dividend_growth_quality_bonus_component
        @recommendation.dividend_growth_years.to_i >= 25 ? 10 : 0
      end

      def quote_quality_component
        return 5 if @quote_flags[:quote_quality] == "ok"
        return -10 if @quote_flags[:quote_quality] == "suspect"

        0
      end
    end
  end
end
