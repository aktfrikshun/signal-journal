module Signals
  module Scoring
    # Breakout ranking is composed from setup quality, historical edge, upside,
    # reward/risk, and a few conservative penalties. This class preserves the
    # existing weights while making each contribution explicit and testable.
    class BreakoutScorer
      def initialize(recommendation:, metrics:, missing_fields:, has_open_trade:, theme_score:, weights:)
        @recommendation = recommendation
        @metrics = metrics
        @missing_fields = missing_fields
        @has_open_trade = has_open_trade
        @theme_score = theme_score
        @weights = weights
      end

      def scorecard
        ScoreCard.new
          .add(:entry_score, entry_score_component)
          .add(:win_rate, win_rate_component)
          .add(:analyst_upside, analyst_upside_component)
          .add(:reward_risk, reward_risk_component)
          .add(:entry_zone, @metrics[:in_entry_zone] ? @weights[:good_entry_zone] : 0)
          .add(:upside_remaining, @metrics[:upside_pct].present? && @metrics[:upside_pct] >= 15 ? 5 : 0)
          .add(:near_target_penalty, @metrics[:near_target] ? @weights[:near_target_penalty] : 0)
          .add(:missing_fields_penalty, critical_missing_fields.any? ? @weights[:missing_fields_penalty] : 0)
          .add(:open_trade_penalty, @has_open_trade ? @weights[:open_trade_penalty] : 0)
          .add(:invalidated_penalty, @metrics[:below_stop] ? @weights[:invalidated_penalty] : 0)
          .add(:theme_alignment_bonus, [@theme_score / 3, 8].min)
      end

      private

      def entry_score_component
        return @weights[:strong_entry_score] if @recommendation.entry_score.to_i >= 80
        return 10 if @recommendation.entry_score.to_i.between?(70, 79)
        return -5 if @recommendation.entry_score.present? && @recommendation.entry_score.to_i < 60

        0
      end

      def win_rate_component
        return @weights[:good_win_rate] if @recommendation.win_rate.to_d >= 55
        return 8 if @recommendation.win_rate.to_d.between?(45, 54.999)
        return -8 if @recommendation.win_rate.present? && @recommendation.win_rate.to_d < 45

        0
      end

      def analyst_upside_component
        return @weights[:strong_analyst_upside] if @recommendation.analyst_upside.to_d >= 20
        return 8 if @recommendation.analyst_upside.to_d.between?(10, 19.999)
        return -5 if @recommendation.analyst_upside.present? && @recommendation.analyst_upside.to_d < 10

        0
      end

      def reward_risk_component
        return 0 unless @metrics[:reward_risk_ratio].present?
        return @weights[:favorable_reward_risk] if @metrics[:reward_risk_ratio] >= 2.0
        return 10 if @metrics[:reward_risk_ratio].between?(1.5, 1.99)
        return 5 if @metrics[:reward_risk_ratio].between?(1.0, 1.49)
        return -10 if @metrics[:reward_risk_ratio] < 1.0

        0
      end

      def critical_missing_fields
        @missing_fields & %w[entry_price target stop last_price]
      end
    end
  end
end
