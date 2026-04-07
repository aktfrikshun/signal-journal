module Review
  class SystemTuningSuggester
    DEFAULT_WINDOW_DAYS = 14
    STARTER_THRESHOLD_BAND = 48..55
    LOW_WIN_RATE_THRESHOLD = 40
    STALE_SIGNAL_DAYS = 14
    REWARD_RISK_REVIEW_BAND = 1.6..1.99
    OUTCOME_WINNER_THRESHOLD = MissedWinnerClassifier::WINNER_THRESHOLD_PCT

    def self.call(days: DEFAULT_WINDOW_DAYS, strategy_type: nil, theme: nil, source: nil)
      new(days:, strategy_type:, theme:, source:).call
    end

    def initialize(days: DEFAULT_WINDOW_DAYS, strategy_type: nil, theme: nil, source: nil)
      @days = normalized_days(days)
      @strategy_type = strategy_type.presence
      @theme = theme.presence
      @source = source.presence
    end

    def call
      suggestions = build_suggestions.compact.sort_by do |suggestion|
        [-confidence_weight(suggestion[:confidence]), suggestion[:keep_current] ? 1 : 0, suggestion[:title].to_s]
      end

      {
        days: @days,
        filters: {
          strategy_type: @strategy_type,
          theme: @theme,
          source: @source
        },
        summary: summary_for(suggestions),
        suggestions: suggestions,
        supporting_evidence: suggestions.map { |suggestion| evidence_row_for(suggestion) }
      }
    end

    private

    def build_suggestions
      [
        starter_threshold_suggestion,
        reward_risk_suggestion,
        low_win_rate_watch_suggestion,
        staleness_suggestion,
        noise_reinforcement_suggestion,
        incomplete_data_reinforcement_suggestion
      ]
    end

    def starter_threshold_suggestion
      candidates = missed_rows.select do |row|
        %w[early_move high_quality_miss].include?(row[:classification]) &&
          row[:strategy_type] == "breakout_trade" &&
          row[:starter_candidate] != true &&
          row[:quote_quality] == "ok" &&
          STARTER_THRESHOLD_BAND.cover?(row[:deterministic_score].to_f) &&
          row[:momentum_score].to_f >= Signals::RecommendationAnalyzer::STARTER_MIN_MOMENTUM
      end
      return if candidates.size < 2

      {
        suggestion_type: "starter_candidate_threshold",
        keep_current: false,
        title: "Starter candidate threshold may be slightly too strict",
        summary: "#{candidates.size} recent early moves or high-quality misses sat in the #{STARTER_THRESHOLD_BAND.begin}-#{STARTER_THRESHOLD_BAND.end} score band with clean quotes and strong momentum before confirmation.",
        evidence: {
          sample_size: candidates.size,
          early_or_high_quality_misses: candidates.size,
          average_deterministic_score: average_for(candidates, :deterministic_score),
          average_momentum_score: average_for(candidates, :momentum_score),
          starter_threshold: Signals::RecommendationAnalyzer::STARTER_MIN_SCORE
        },
        confidence: bounded_confidence(sample_size: candidates.size, consistency_ratio: 0.75),
        suggested_change: "Consider testing starter candidate threshold of 50 instead of #{Signals::RecommendationAnalyzer::STARTER_MIN_SCORE} for quote_quality=ok setups with momentum >= #{Signals::RecommendationAnalyzer::STARTER_MIN_MOMENTUM}.",
        affected_metrics: %w[deterministic_score momentum_score quote_quality starter_candidate pre_breakout_score],
        caution_notes: "Do not lower the threshold globally for fallback quotes, incomplete rows, or weak-edge setups."
      }
    end

    def reward_risk_suggestion
      candidates = missed_rows.select do |row|
        %w[early_move high_quality_miss].include?(row[:classification]) &&
          row[:strategy_type] == "breakout_trade" &&
          row[:quote_quality] == "ok" &&
          REWARD_RISK_REVIEW_BAND.cover?(row[:reward_risk_ratio].to_f) &&
          row[:deterministic_score].to_f >= 55
      end
      return if candidates.size < 2

      {
        suggestion_type: "reward_risk_threshold",
        keep_current: false,
        title: "Reward/risk gate may be excluding some clean near-breakout setups",
        summary: "#{candidates.size} recent strong misses had reward/risk between #{REWARD_RISK_REVIEW_BAND.begin}x and #{REWARD_RISK_REVIEW_BAND.end}x while still producing clean outcomes.",
        evidence: {
          sample_size: candidates.size,
          average_reward_risk_ratio: average_for(candidates, :reward_risk_ratio),
          average_deterministic_score: average_for(candidates, :deterministic_score),
          current_buy_now_threshold: Signals::RecommendationAnalyzer::BUY_NOW_MIN_REWARD_RISK
        },
        confidence: bounded_confidence(sample_size: candidates.size, consistency_ratio: 0.65),
        suggested_change: "Consider reviewing the #{Signals::RecommendationAnalyzer::BUY_NOW_MIN_REWARD_RISK}x buy_now reward/risk threshold for high-win-rate breakout setups, or letting starter candidates tolerate the 1.6x-1.9x band.",
        affected_metrics: %w[reward_risk_ratio deterministic_score win_rate starter_candidate],
        caution_notes: "Do not relax reward/risk for weak momentum or low-quality quote setups."
      }
    end

    def low_win_rate_watch_suggestion
      candidates = watch_analyses.select do |analysis|
        recommendation = analysis.signal_recommendation
        recommendation.breakout_trade? &&
          recommendation.win_rate.present? &&
          recommendation.win_rate.to_f < LOW_WIN_RATE_THRESHOLD
      end
      return if candidates.size < 4

      successful = candidates.count { |analysis| quality_outcome?(analysis.signal_recommendation) }
      unsuccessful = candidates.size - successful
      return unless unsuccessful >= successful * 3

      {
        suggestion_type: "low_win_rate_watch_suppression",
        keep_current: false,
        title: "Low win-rate names may be cluttering the watch list",
        summary: "#{candidates.size} recent watch candidates had win_rate below #{LOW_WIN_RATE_THRESHOLD}, and only #{successful} produced a strong later outcome.",
        evidence: {
          sample_size: candidates.size,
          low_win_rate_watch_count: candidates.size,
          strong_outcome_count: successful,
          weak_outcome_count: unsuccessful,
          average_breakout_score: average_for(candidates, :breakout_score)
        },
        confidence: bounded_confidence(sample_size: candidates.size, consistency_ratio: ratio_for(unsuccessful, candidates.size)),
        suggested_change: "Consider suppressing watch labels for win_rate < #{LOW_WIN_RATE_THRESHOLD} unless breakout score is already strong.",
        affected_metrics: %w[win_rate breakout_score deterministic_score recommendation],
        caution_notes: "Keep room for rare exceptions when momentum and breakout pressure are both unusually strong."
      }
    end

    def staleness_suggestion
      candidates = analyses.select do |analysis|
        analysis.signal_recommendation.breakout_trade? &&
          analysis.signal_recommendation.recommendation_date.present? &&
          (analysis.analysis_date.to_date - analysis.signal_recommendation.recommendation_date).to_i > STALE_SIGNAL_DAYS
      end
      return if candidates.size < 3

      quality = candidates.count { |analysis| quality_outcome?(analysis.signal_recommendation) }
      return unless quality <= 1

      {
        suggestion_type: "staleness_penalty",
        keep_current: false,
        title: "Older signals may deserve a stronger staleness penalty",
        summary: "#{candidates.size} analyzed signals were more than #{STALE_SIGNAL_DAYS} days old, and only #{quality} produced a strong later outcome.",
        evidence: {
          sample_size: candidates.size,
          stale_signal_count: candidates.size,
          quality_outcome_count: quality,
          average_days_old: average_days_old_for(candidates)
        },
        confidence: bounded_confidence(sample_size: candidates.size, consistency_ratio: ratio_for(candidates.size - quality, candidates.size)),
        suggested_change: "Consider increasing the stale-signal penalty after day #{STALE_SIGNAL_DAYS} so old breakout ideas surface less often without being removed entirely.",
        affected_metrics: %w[recommendation_date held_days deterministic_score recommendation],
        caution_notes: "Do not bury older names that still have exceptional momentum, quote quality, and breakout pressure."
      }
    end

    def noise_reinforcement_suggestion
      total = missed_rows.size
      return if total < 3

      noise_count = missed_rows.count { |row| row[:classification] == "noise" }
      noise_ratio = ratio_for(noise_count, total)
      return unless noise_ratio >= 0.6

      {
        suggestion_type: "noise_filter_reinforcement",
        keep_current: true,
        title: "Continue suppressing low-quality noisy setups",
        summary: "#{noise_count} of #{total} recent missed winners were still classified as noise, which suggests the system is mostly avoiding junk rather than missing obvious trades.",
        evidence: {
          sample_size: total,
          noise_count: noise_count,
          noise_ratio: noise_ratio,
          high_quality_miss_count: missed_rows.count { |row| row[:classification] == "high_quality_miss" },
          early_move_count: missed_rows.count { |row| row[:classification] == "early_move" }
        },
        confidence: bounded_confidence(sample_size: total, consistency_ratio: noise_ratio),
        suggested_change: "Keep current low-quality suppression behavior. The evidence supports staying selective rather than loosening the engine broadly.",
        affected_metrics: %w[deterministic_score quote_quality recommendation missed_winner_classification],
        caution_notes: "If early-move counts rise later, revisit starter-candidate tuning instead of weakening the whole watch list."
      }
    end

    def incomplete_data_reinforcement_suggestion
      candidates = analyses.select(&:data_incomplete?)
      return if candidates.size < 3

      quality = candidates.count { |analysis| quality_outcome?(analysis.signal_recommendation) }
      return unless quality <= 1

      {
        suggestion_type: "incomplete_data_reinforcement",
        keep_current: true,
        title: "Continue treating incomplete-data rows cautiously",
        summary: "#{candidates.size} incomplete-data analyses appeared in the review window, and only #{quality} produced a strong outcome.",
        evidence: {
          sample_size: candidates.size,
          incomplete_count: candidates.size,
          quality_outcome_count: quality
        },
        confidence: bounded_confidence(sample_size: candidates.size, consistency_ratio: ratio_for(candidates.size - quality, candidates.size)),
        suggested_change: "Keep excluding incomplete rows from Chloe Brief by default and continue penalizing incomplete breakout setups.",
        affected_metrics: %w[missing_fields deterministic_score recommendation],
        caution_notes: "If data quality improves later, revisit the penalties instead of carrying permanent assumptions."
      }
    end

    def analyses
      @analyses ||= begin
        scoped = SignalAnalysis
          .includes(signal_recommendation: :trade)
          .where(analysis_date: @days.days.ago.to_date..Date.current)
          .order(analysis_date: :desc, updated_at: :desc)

        scoped = scoped.joins(:signal_recommendation).where(signal_recommendations: { strategy_type: @strategy_type }) if @strategy_type.present?
        scoped = scoped.joins(:signal_recommendation).where(signal_recommendations: { theme: @theme }) if @theme.present?
        scoped = scoped.joins(:signal_recommendation).where(signal_recommendations: { source: @source }) if @source.present?

        scoped.to_a.uniq { |analysis| analysis.signal_recommendation_id }
      end
    end

    def watch_analyses
      @watch_analyses ||= analyses.select(&:watch_recommendation?)
    end

    def missed_rows
      @missed_rows ||= Review::MissedWinnersReport.call(
        days: @days,
        strategy_type: @strategy_type,
        theme: @theme,
        source: @source
      )[:rows]
    end

    def quality_outcome?(recommendation)
      trade_positive?(recommendation) || missed_quality_outcome?(recommendation) || direct_winner?(recommendation)
    end

    def trade_positive?(recommendation)
      recommendation.trade.present? && recommendation.trade.unrealized_result_pct.to_f >= OUTCOME_WINNER_THRESHOLD
    end

    def missed_quality_outcome?(recommendation)
      row = missed_row_by_recommendation_id[recommendation.id]
      row.present? && row[:classification].in?(%w[high_quality_miss early_move])
    end

    def direct_winner?(recommendation)
      recommendation.max_gain_seen_pct(window_days: @days).to_f >= OUTCOME_WINNER_THRESHOLD ||
        recommendation.current_return_pct.to_f >= OUTCOME_WINNER_THRESHOLD
    end

    def missed_row_by_recommendation_id
      @missed_row_by_recommendation_id ||= missed_rows.index_by { |row| row[:signal_recommendation].id }
    end

    def summary_for(suggestions)
      {
        suggestion_count: suggestions.size,
        high_confidence_count: suggestions.count { |suggestion| suggestion[:confidence] == "high" },
        keep_current_count: suggestions.count { |suggestion| suggestion[:keep_current] },
        review_window_days: @days
      }
    end

    def evidence_row_for(suggestion)
      {
        category: suggestion[:suggestion_type],
        title: suggestion[:title],
        confidence: suggestion[:confidence],
        keep_current: suggestion[:keep_current],
        sample_size: suggestion.dig(:evidence, :sample_size)
      }
    end

    def average_for(collection, attribute)
      values = collection.filter_map do |item|
        value = item.is_a?(Hash) ? item[attribute] : item.public_send(attribute)
        value&.to_f
      end
      return nil if values.empty?

      (values.sum / values.size).round(2)
    end

    def average_days_old_for(collection)
      values = collection.filter_map do |analysis|
        next unless analysis.signal_recommendation.recommendation_date.present?

        (analysis.analysis_date.to_date - analysis.signal_recommendation.recommendation_date).to_i
      end
      return nil if values.empty?

      (values.sum.to_f / values.size).round(1)
    end

    def ratio_for(numerator, denominator)
      return 0.0 if denominator.to_i <= 0

      numerator.to_f / denominator.to_f
    end

    def bounded_confidence(sample_size:, consistency_ratio:)
      return "high" if sample_size >= 6 && consistency_ratio >= 0.75
      return "medium" if sample_size >= 3 && consistency_ratio >= 0.6

      "low"
    end

    def confidence_weight(confidence)
      case confidence.to_s
      when "high"
        3
      when "medium"
        2
      else
        1
      end
    end

    def normalized_days(days)
      value = days.to_i
      value.positive? ? value : DEFAULT_WINDOW_DAYS
    end
  end
end
