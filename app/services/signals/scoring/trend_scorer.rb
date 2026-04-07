module Signals
  module Scoring
    # Trend and theme-watchlist ranking stays intentionally simple: trend structure
    # is the core signal, while quote quality, missing fields, and theme alignment
    # provide small additive adjustments to the canonical ranking score.
    class TrendScorer
      def initialize(missing_fields:, quote_flags:, trend:, theme_score:)
        @missing_fields = missing_fields
        @quote_flags = quote_flags
        @trend = trend
        @theme_score = theme_score
      end

      def scorecard
        ScoreCard.new
          .add(:above_20_day, @trend[:above_20] ? 15 : 0)
          .add(:above_50_day, @trend[:above_50] ? 15 : 0)
          .add(:pullback_held, @trend[:pullback_held] ? 10 : 0)
          .add(:higher_lows, @trend[:higher_lows] ? 10 : 0)
          .add(:moderate_volatility, @trend[:moderate_volatility] ? 10 : 0)
          .add(:erratic_penalty, @trend[:erratic] ? -15 : 0)
          .add(:trend_broken_penalty, @trend[:trend_broken] ? -10 : 0)
          .add(:quote_quality, quote_quality_component)
          .add(:missing_fields_penalty, @missing_fields.any? ? -5 : 0)
          .add(:theme_alignment_bonus, [@theme_score, 20].min)
      end

      private

      def quote_quality_component
        return 5 if @quote_flags[:quote_quality] == "ok"
        return -10 if @quote_flags[:quote_quality] == "suspect"

        0
      end
    end
  end
end
