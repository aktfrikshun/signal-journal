module Review
  class MissedWinnerClassifier
    WINNER_THRESHOLD_PCT = 5.0
    HIGH_QUALITY_SCORE_THRESHOLD = 55
    EARLY_MOVE_SCORE_THRESHOLD = 40
    HIGH_QUALITY_REWARD_RISK = 1.8
    HIGH_QUALITY_MOMENTUM_THRESHOLD = 15
    HIGH_QUALITY_BREAKOUT_THRESHOLD = 15
    STARTER_PRE_BREAKOUT_THRESHOLD = 45

    def self.call(signal_recommendation:, analysis: nil, window_days: 14)
      new(signal_recommendation:, analysis:, window_days:).call
    end

    def initialize(signal_recommendation:, analysis: nil, window_days: 14)
      @signal_recommendation = signal_recommendation
      @analysis = analysis || latest_relevant_analysis
      @window_days = window_days
    end

    def call
      metrics = build_metrics
      classification, reasons, confidence = classify(metrics)

      {
        classification: classification,
        classification_reasons: reasons,
        confidence: confidence,
        metrics: metrics
      }
    end

    private

    def classify(metrics)
      return ["noise", ["Later winner threshold was not met"], "low"] unless later_winner?(metrics)
      return ["noise", ["Trade already existed or the recommendation was acted on"], "high"] unless metrics[:not_acted_on]

      if high_quality_miss?(metrics)
        ["high_quality_miss", high_quality_reasons(metrics), high_quality_confidence(metrics)]
      elsif early_move?(metrics)
        ["early_move", early_move_reasons(metrics), early_move_confidence(metrics)]
      else
        ["noise", noise_reasons(metrics), noise_confidence(metrics)]
      end
    end

    def high_quality_miss?(metrics)
      metrics[:deterministic_score].to_f >= HIGH_QUALITY_SCORE_THRESHOLD &&
        metrics[:quote_quality] == "ok" &&
        !metrics[:data_incomplete] &&
        !major_disqualifier?(metrics) &&
        (
          metrics[:starter_candidate] ||
          metrics[:pre_breakout_score].to_f >= STARTER_PRE_BREAKOUT_THRESHOLD ||
          metrics[:reward_risk_ratio].to_f >= HIGH_QUALITY_REWARD_RISK ||
          metrics[:momentum_score].to_f >= HIGH_QUALITY_MOMENTUM_THRESHOLD ||
          metrics[:breakout_score].to_f >= HIGH_QUALITY_BREAKOUT_THRESHOLD
        )
    end

    def early_move?(metrics)
      metrics[:quote_quality] == "ok" &&
        !metrics[:data_incomplete] &&
        metrics[:deterministic_score].to_f >= EARLY_MOVE_SCORE_THRESHOLD &&
        metrics[:deterministic_score].to_f < HIGH_QUALITY_SCORE_THRESHOLD &&
        (
          metrics[:starter_candidate] ||
          metrics[:momentum_score].to_f < HIGH_QUALITY_MOMENTUM_THRESHOLD ||
          metrics[:breakout_score].to_f < HIGH_QUALITY_BREAKOUT_THRESHOLD ||
          metrics[:buy_now_eligible] != true
        )
    end

    def major_disqualifier?(metrics)
      metrics[:quote_quality].in?(%w[suspect fallback warning]) ||
        metrics[:data_incomplete] ||
        metrics[:reward_risk_ratio].present? && metrics[:reward_risk_ratio].to_f < 1.0
    end

    def later_winner?(metrics)
      metrics[:max_gain_seen_pct].to_f >= WINNER_THRESHOLD_PCT ||
        metrics[:current_return_pct].to_f >= WINNER_THRESHOLD_PCT
    end

    def high_quality_reasons(metrics)
      reasons = []
      reasons << "Deterministic score was strong at decision time"
      reasons << "Quote quality was clean"
      reasons << "Reward/risk was decent" if metrics[:reward_risk_ratio].to_f >= HIGH_QUALITY_REWARD_RISK
      reasons << "Momentum was reasonably strong" if metrics[:momentum_score].to_f >= HIGH_QUALITY_MOMENTUM_THRESHOLD
      reasons << "Breakout readiness was reasonably strong" if metrics[:breakout_score].to_f >= HIGH_QUALITY_BREAKOUT_THRESHOLD
      reasons << "It was already flagged as a starter candidate" if metrics[:starter_candidate]
      reasons << "Later performance cleared the winner threshold"
      reasons
    end

    def early_move_reasons(metrics)
      reasons = []
      reasons << "Later performance cleared the winner threshold"
      reasons << "Breakout confirmation had not yet triggered" if metrics[:breakout_score].to_f < HIGH_QUALITY_BREAKOUT_THRESHOLD
      reasons << "Momentum was not fully confirmed" if metrics[:momentum_score].to_f < HIGH_QUALITY_MOMENTUM_THRESHOLD
      reasons << "Buy-now gates were not passed at decision time" unless metrics[:buy_now_eligible]
      reasons << "It was close enough to surface as a starter candidate" if metrics[:starter_candidate]
      reasons << "Setup quality was moderate rather than strong"
      reasons
    end

    def noise_reasons(metrics)
      reasons = []
      reasons << "Historical edge was weak" if metrics[:deterministic_score].to_f < EARLY_MOVE_SCORE_THRESHOLD
      reasons << "Data was incomplete at time of decision" if metrics[:data_incomplete]
      reasons << "Quote quality was suspect" if metrics[:quote_quality].in?(%w[suspect fallback warning])
      reasons << "Reward/risk was poor" if metrics[:reward_risk_ratio].present? && metrics[:reward_risk_ratio].to_f < 1.0
      reasons << "Momentum and breakout confirmation were weak" if metrics[:momentum_score].to_f < HIGH_QUALITY_MOMENTUM_THRESHOLD && metrics[:breakout_score].to_f < HIGH_QUALITY_BREAKOUT_THRESHOLD
      reasons << "Later move was not supported by strong setup quality"
      reasons.uniq
    end

    def high_quality_confidence(metrics)
      return "high" if metrics[:deterministic_score].to_f >= 65 && metrics[:quote_quality] == "ok"

      "medium"
    end

    def early_move_confidence(metrics)
      return "medium" if metrics[:quote_quality] == "ok"

      "low"
    end

    def noise_confidence(metrics)
      return "high" if metrics[:data_incomplete] || metrics[:quote_quality].in?(%w[suspect fallback warning])

      "medium"
    end

    def build_metrics
      metadata = @analysis&.metadata_json || {}

      {
        deterministic_score: @analysis&.deterministic_score&.to_f,
        momentum_score: @analysis&.momentum_score&.to_f,
        breakout_score: @analysis&.breakout_score&.to_f,
        reward_risk_ratio: @analysis&.reward_risk_ratio&.to_f,
        pre_breakout_score: @analysis&.pre_breakout_score&.to_f,
        recommendation: @analysis&.recommendation,
        display_recommendation: @analysis&.display_recommendation,
        quote_quality: metadata["quote_quality"].presence || "ok",
        buy_now_eligible: @analysis&.buy_now_eligible? || false,
        starter_candidate: @analysis&.starter_candidate? || false,
        data_incomplete: @analysis&.data_incomplete? || false,
        current_return_pct: @signal_recommendation.current_return_pct&.to_f,
        max_gain_seen_pct: @signal_recommendation.max_gain_seen_pct(window_days: @window_days)&.to_f,
        max_drawdown_seen_pct: @signal_recommendation.max_drawdown_seen_pct(window_days: @window_days)&.to_f,
        days_tracked: @signal_recommendation.days_tracked,
        not_acted_on: @signal_recommendation.not_acted_on?
      }
    end

    def latest_relevant_analysis
      @signal_recommendation.signal_analyses.order(analysis_date: :desc, updated_at: :desc).first
    end
  end
end
