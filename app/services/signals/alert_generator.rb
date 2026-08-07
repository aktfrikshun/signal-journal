module Signals
  class AlertGenerator
    SCORE_DELTA_THRESHOLD = 10.0
    REWARD_RISK_DROP_THRESHOLD = 0.4
    DUPLICATE_SUPPRESSION_HOURS = 12
    MIN_THEME_CLUSTER_SIZE = 2
    MIN_SUB_THEME_STRENGTHENING_DELTA = 2

    def self.call(current_analyses:, triggered_at: Time.current)
      new(current_analyses:, triggered_at:).call
    end

    def self.call_intraday(transitions:, triggered_at: Time.current, duplicate_suppression_minutes: 45)
      new(current_analyses: [], triggered_at:).call_intraday(
        transitions: transitions,
        duplicate_suppression_minutes: duplicate_suppression_minutes
      )
    end

    def initialize(current_analyses:, triggered_at:)
      @current_analyses = Array(current_analyses).compact
      @triggered_at = triggered_at
      @alerts = []
    end

    def call
      return [] if @current_analyses.empty?

      build_symbol_transition_alerts
      build_theme_alerts
      persist_alerts
    end

    def call_intraday(transitions:, duplicate_suppression_minutes:)
      Array(transitions).each do |transition|
        analysis = transition[:analysis]
        current_state = transition[:current_state]
        previous_state = transition[:previous_state]

        Array(transition[:events]).each do |event|
          emit_intraday_alert(
            analysis: analysis,
            current_state: current_state,
            previous_state: previous_state,
            event: event,
            duplicate_suppression_minutes: duplicate_suppression_minutes
          )
        end
      end

      persist_alerts
    end

    private

    attr_reader :triggered_at

    def build_symbol_transition_alerts
      previous_by_recommendation_id = latest_previous_analyses_by_recommendation_id

      @current_analyses.each do |current|
        previous = previous_by_recommendation_id[current.signal_recommendation_id]
        next if previous.blank?

        maybe_emit_breakout_confirmed(current, previous)
        maybe_emit_starter_candidate_detected(current, previous)
        maybe_emit_breakout_failed(current, previous)
        maybe_emit_compounder_leader_alerts(current, previous)
        maybe_emit_ranking_alerts(current, previous)
        maybe_emit_risk_alerts(current, previous)
      end
    end

    def build_theme_alerts
      previous_date = previous_analysis_date
      return if previous_date.blank?

      current_rows = strong_rows_for(@current_analyses)
      previous_rows = strong_rows_for(SignalAnalysis.for_date(previous_date).includes(:signal_recommendation).to_a)

      build_sub_theme_strengthening_alerts(current_rows, previous_rows)
      build_new_theme_cluster_alerts(current_rows, previous_rows)
      build_theme_rotation_alert(current_rows, previous_rows)
    end

    def strong_rows_for(rows)
      rows.select { |analysis| analysis.tier.in?(%w[elite strong]) }
    end

    def latest_previous_analyses_by_recommendation_id
      current_ids = @current_analyses.map(&:id)
      recommendation_ids = @current_analyses.map(&:signal_recommendation_id).uniq

      SignalAnalysis
        .where(signal_recommendation_id: recommendation_ids)
        .where.not(id: current_ids)
        .order(signal_recommendation_id: :asc, analysis_date: :desc, updated_at: :desc)
        .each_with_object({}) do |analysis, memo|
          memo[analysis.signal_recommendation_id] ||= analysis
        end
    end

    def previous_analysis_date
      SignalAnalysis
        .where("analysis_date < ?", @current_analyses.max_by(&:analysis_date).analysis_date)
        .maximum(:analysis_date)
    end

    def maybe_emit_breakout_confirmed(current, previous)
      return unless current.strategy_group == "trade_setup"
      return unless current.buy_now_recommendation?
      return if previous.buy_now_recommendation?

      emit_alert(
        current:,
        previous:,
        alert_type: "breakout_confirmed",
        category: "trade_setup",
        severity: "high",
        message: "#{current.signal_recommendation.symbol} moved into Buy Now after breakout confirmation.",
        metadata: {
          from_recommendation: previous.recommendation,
          to_recommendation: current.recommendation,
          current_score: current.ranking_score
        }
      )
    end

    def maybe_emit_starter_candidate_detected(current, previous)
      return unless current.strategy_group == "trade_setup"
      return unless current.starter_candidate?
      return if previous.starter_candidate?
      return if suppress_low_confidence?(current)

      emit_alert(
        current:,
        previous:,
        alert_type: "starter_candidate_detected",
        category: "trade_setup",
        severity: current.high_confidence? ? "high" : "medium",
        message: "#{current.signal_recommendation.symbol} became a starter candidate before full breakout confirmation.",
        metadata: {
          pre_breakout_score: current.pre_breakout_score,
          momentum_score: current.momentum_score,
          breakout_score: current.breakout_score
        }
      )
    end

    def maybe_emit_breakout_failed(current, previous)
      return unless current.strategy_group == "trade_setup"
      return unless previous.buy_now_recommendation? || previous.starter_candidate?
      return unless current.skip_recommendation? || current.late_entry?

      emit_alert(
        current:,
        previous:,
        alert_type: "breakout_failed",
        category: "trade_setup",
        severity: "high",
        message: "#{current.signal_recommendation.symbol} lost its actionable breakout setup and now looks invalidated.",
        metadata: {
          previous_recommendation: previous.recommendation,
          current_recommendation: current.recommendation,
          current_timing: current.entry_timing
        }
      )
    end

    def maybe_emit_compounder_leader_alerts(current, previous)
      return unless current.strategy_group == "compounder"

      if current.strategy_type == "trend_compounder" &&
         current.ranking_score.to_f >= 70 &&
         current.confidence.in?(%w[high medium]) &&
         previous.ranking_score.to_f < 70
        emit_alert(
          current:,
          previous:,
          alert_type: "new_trend_leader",
          category: "compounder",
          severity: current.high_confidence? ? "high" : "medium",
          message: "#{current.signal_recommendation.symbol} surfaced as a new trend compounder leader.",
          metadata: {
            compounder_score: current.compounder_score,
            trend_quality_score: current.trend_quality_score,
            theme: current.theme
          }
        )
      end

      if current.strategy_type == "dividend_compounder" &&
         current.dividend_yield.to_f >= 2.0 &&
         current.ranking_score.to_f >= 70 &&
         previous.ranking_score.to_f < 70
        emit_alert(
          current:,
          previous:,
          alert_type: "dividend_leader_detected",
          category: "compounder",
          severity: current.high_confidence? ? "high" : "medium",
          message: "#{current.signal_recommendation.symbol} now stands out as a dividend compounder leader.",
          metadata: {
            dividend_yield: current.dividend_yield,
            total_return_1y: current.total_return_1y,
            total_return_3y: current.total_return_3y
          }
        )
      end

      if current.optimal_entry? && !previous.optimal_entry? && !current.skip_recommendation?
        emit_alert(
          current:,
          previous:,
          alert_type: "pullback_to_optimal_entry",
          category: "compounder",
          severity: current.high_confidence? ? "high" : "medium",
          message: "#{current.signal_recommendation.symbol} pulled back into a more optimal compounder entry zone.",
          metadata: {
            from_timing: previous.entry_timing,
            to_timing: current.entry_timing,
            pullback_quality_score: current.pullback_quality_score
          }
        )
      end

      if current.ranking_score.to_f <= previous.ranking_score.to_f - SCORE_DELTA_THRESHOLD &&
         current.recommendation == "skip"
        emit_alert(
          current:,
          previous:,
          alert_type: "compounder_degrading",
          category: "compounder",
          severity: "medium",
          message: "#{current.signal_recommendation.symbol} degraded from a usable compounder profile to avoid.",
          metadata: {
            previous_score: previous.ranking_score,
            current_score: current.ranking_score
          }
        )
      end
    end

    def maybe_emit_ranking_alerts(current, previous)
      if previous.tier != "elite" && current.tier == "elite"
        emit_alert(
          current:,
          previous:,
          alert_type: "entered_elite_tier",
          category: "ranking",
          severity: "high",
          message: "#{current.signal_recommendation.symbol} entered the elite tier.",
          metadata: {
            previous_tier: previous.tier,
            current_tier: current.tier,
            ranking_score: current.ranking_score
          }
        )
      end

      if previous.tier == "elite" && current.tier != "elite"
        emit_alert(
          current:,
          previous:,
          alert_type: "dropped_from_elite",
          category: "ranking",
          severity: "medium",
          message: "#{current.signal_recommendation.symbol} dropped out of the elite tier.",
          metadata: {
            previous_tier: previous.tier,
            current_tier: current.tier,
            ranking_score: current.ranking_score
          }
        )
      end

      score_delta = current.ranking_score.to_f - previous.ranking_score.to_f
      return if score_delta.abs < SCORE_DELTA_THRESHOLD
      return if suppress_low_confidence?(current) && score_delta.positive?

      emit_alert(
        current:,
        previous:,
        alert_type: score_delta.positive? ? "large_score_increase" : "large_score_decrease",
        category: "ranking",
        severity: score_delta.positive? ? "medium" : "low",
        message: "#{current.signal_recommendation.symbol} changed by #{score_delta.round(1)} ranking points.",
        metadata: {
          score_delta: score_delta.round(1),
          previous_score: previous.ranking_score,
          current_score: current.ranking_score
        }
      )
    end

    def maybe_emit_risk_alerts(current, previous)
      if !previous.late_entry? && current.late_entry?
        emit_alert(
          current:,
          previous:,
          alert_type: "became_late_entry",
          category: "risk",
          severity: "high",
          message: "#{current.signal_recommendation.symbol} is now a late entry and chase risk is elevated.",
          metadata: {
            previous_timing: previous.entry_timing,
            current_timing: current.entry_timing
          }
        )
      end

      if reward_risk_deteriorated?(current, previous)
        emit_alert(
          current:,
          previous:,
          alert_type: "reward_risk_deterioration",
          category: "risk",
          severity: "medium",
          message: "#{current.signal_recommendation.symbol} saw reward/risk deteriorate meaningfully.",
          metadata: {
            previous_reward_risk_ratio: previous.reward_risk_ratio,
            current_reward_risk_ratio: current.reward_risk_ratio
          }
        )
      end

      if confidence_dropped?(current, previous)
        emit_alert(
          current:,
          previous:,
          alert_type: "confidence_drop",
          category: "risk",
          severity: "medium",
          message: "#{current.signal_recommendation.symbol} lost confidence versus the prior run.",
          metadata: {
            previous_confidence: previous.confidence,
            current_confidence: current.confidence
          }
        )
      end

      if data_quality_issue?(current, previous)
        emit_alert(
          current:,
          previous:,
          alert_type: "data_quality_issue",
          category: "risk",
          severity: "high",
          message: "#{current.signal_recommendation.symbol} now has a data-quality issue that weakens the setup.",
          metadata: {
            quote_quality: current.metadata_json["quote_quality"],
            missing_fields: current.missing_fields
          }
        )
      end
    end

    def reward_risk_deteriorated?(current, previous)
      return false if current.reward_risk_ratio.blank? || previous.reward_risk_ratio.blank?

      current.reward_risk_ratio.to_f <= previous.reward_risk_ratio.to_f - REWARD_RISK_DROP_THRESHOLD
    end

    def confidence_dropped?(current, previous)
      confidence_rank(current.confidence) > confidence_rank(previous.confidence)
    end

    def confidence_rank(value)
      { "high" => 0, "medium" => 1, "low" => 2 }.fetch(value.to_s, 9)
    end

    def data_quality_issue?(current, previous)
      current_quality = current.metadata_json["quote_quality"].to_s
      previous_quality = previous.metadata_json["quote_quality"].to_s

      current.data_incomplete? ||
        (%w[fallback suspect].include?(current_quality) && current_quality != previous_quality)
    end

    def build_sub_theme_strengthening_alerts(current_rows, previous_rows)
      current_counts = count_by_sub_theme(current_rows)
      previous_counts = count_by_sub_theme(previous_rows)

      current_counts.each do |sub_theme, current_count|
        previous_count = previous_counts.fetch(sub_theme, 0)
        next unless current_count >= MIN_THEME_CLUSTER_SIZE
        next unless (current_count - previous_count) >= MIN_SUB_THEME_STRENGTHENING_DELTA

        emit_system_alert(
          alert_type: "sub_theme_strengthening",
          category: "theme",
          severity: "medium",
          message: "#{sub_theme.humanize} strengthened with #{current_count} strong or elite names.",
          metadata: {
            sub_theme: sub_theme,
            previous_count: previous_count,
            current_count: current_count
          }
        )
      end
    end

    def build_new_theme_cluster_alerts(current_rows, previous_rows)
      current_counts = count_by_theme(current_rows)
      previous_counts = count_by_theme(previous_rows)

      current_counts.each do |theme, current_count|
        next unless current_count >= MIN_THEME_CLUSTER_SIZE
        next unless previous_counts.fetch(theme, 0).zero?

        emit_system_alert(
          alert_type: "new_theme_cluster",
          category: "theme",
          severity: "medium",
          message: "#{theme.humanize} formed a new cluster of actionable names.",
          metadata: {
            theme: theme,
            current_count: current_count
          }
        )
      end
    end

    def build_theme_rotation_alert(current_rows, previous_rows)
      current_theme, current_count = dominant_group(count_by_theme(current_rows))
      previous_theme, previous_count = dominant_group(count_by_theme(previous_rows))
      return if current_theme.blank? || previous_theme.blank?
      return if current_theme == previous_theme
      return unless current_count >= MIN_THEME_CLUSTER_SIZE && previous_count >= MIN_THEME_CLUSTER_SIZE

      emit_system_alert(
        alert_type: "theme_rotation",
        category: "theme",
        severity: "low",
        message: "Theme leadership rotated from #{previous_theme.humanize} to #{current_theme.humanize}.",
        metadata: {
          previous_theme: previous_theme,
          previous_count: previous_count,
          current_theme: current_theme,
          current_count: current_count
        }
      )
    end

    def count_by_sub_theme(rows)
      rows.each_with_object(Hash.new(0)) do |analysis, memo|
        sub_theme = analysis.signal_recommendation&.sub_theme.to_s
        next if sub_theme.blank? || sub_theme == "unknown"

        memo[sub_theme] += 1
      end
    end

    def count_by_theme(rows)
      rows.each_with_object(Hash.new(0)) do |analysis, memo|
        theme = analysis.theme.to_s
        next if theme.blank? || theme == "general"

        memo[theme] += 1
      end
    end

    def dominant_group(counts)
      counts.max_by { |_key, count| count } || [nil, nil]
    end

    def suppress_low_confidence?(current)
      current.low_confidence?
    end

    def emit_alert(current:, previous:, alert_type:, category:, severity:, message:, metadata:)
      return if duplicate_recent_alert?(symbol: current.signal_recommendation.symbol, alert_type:)

      @alerts << {
        symbol: current.signal_recommendation.symbol,
        alert_type: alert_type,
        category: category,
        message: message,
        metadata: metadata.to_json,
        severity: severity,
        triggered_at: triggered_at,
        signal_analysis_id: current.id,
        previous_signal_analysis_id: previous.id
      }
    end

    def emit_system_alert(alert_type:, category:, severity:, message:, metadata:)
      return if duplicate_recent_alert?(symbol: nil, alert_type:, metadata:)

      @alerts << {
        symbol: nil,
        alert_type: alert_type,
        category: category,
        message: message,
        metadata: metadata.to_json,
        severity: severity,
        triggered_at: triggered_at,
        signal_analysis_id: @current_analyses.max_by(&:updated_at).id,
        previous_signal_analysis_id: nil
      }
    end

    def emit_intraday_alert(analysis:, current_state:, previous_state:, event:, duplicate_suppression_minutes:)
      return if duplicate_intraday_alert?(
        symbol: current_state.symbol,
        alert_type: event[:alert_type],
        duplicate_suppression_minutes: duplicate_suppression_minutes
      )

      @alerts << {
        symbol: current_state.symbol,
        alert_type: event[:alert_type],
        category: event[:category],
        message: event[:message],
        metadata: event[:metadata].to_json,
        severity: event[:severity],
        triggered_at: triggered_at,
        signal_analysis_id: analysis.id,
        previous_signal_analysis_id: previous_state&.signal_analysis_id
      }
    end

    def duplicate_recent_alert?(symbol:, alert_type:, metadata: nil)
      scope = SignalAlert.where(alert_type:, symbol:).where("triggered_at >= ?", triggered_at - DUPLICATE_SUPPRESSION_HOURS.hours)
      return scope.exists? if metadata.blank?

      key = metadata["theme"].presence || metadata["sub_theme"].presence
      return scope.exists? if key.blank?

      scope.to_a.any? do |alert|
        alert.metadata_json["theme"] == metadata["theme"] || alert.metadata_json["sub_theme"] == metadata["sub_theme"]
      end
    end

    def duplicate_intraday_alert?(symbol:, alert_type:, duplicate_suppression_minutes:)
      SignalAlert
        .where(alert_type: alert_type, symbol: symbol)
        .where("triggered_at >= ?", triggered_at - duplicate_suppression_minutes.to_i.minutes)
        .exists?
    end

    def persist_alerts
      @alerts.map { |attributes| SignalAlert.create!(attributes) }
    end
  end
end
