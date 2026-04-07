module Review
  class MissedWinnersReport
    DEFAULT_WINDOW_DAYS = 14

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
      rows = qualifying_recommendations.filter_map { |recommendation| build_row(recommendation) }

      {
        days: @days,
        filters: {
          strategy_type: @strategy_type,
          theme: @theme,
          source: @source
        },
        summary: summary_for(rows),
        grouped_rows: rows.group_by { |row| row[:classification] },
        rows: rows.sort_by { |row| [-row[:max_gain_seen_pct].to_f, -row[:deterministic_score].to_f, row[:symbol].to_s] }
      }
    end

    private

    def qualifying_recommendations
      scope = SignalRecommendation
        .includes(:trade, :price_snapshots, :signal_analyses)
        .where(recommendation_date: @days.days.ago.to_date..Date.current)

      scope = scope.where(strategy_type: @strategy_type) if @strategy_type.present?
      scope = scope.where(theme: @theme) if @theme.present?
      scope = scope.where(source: @source) if @source.present?

      scope.select(&:not_acted_on?)
    end

    def build_row(recommendation)
      analysis = latest_analysis_for(recommendation)
      classification_result = Review::MissedWinnerClassifier.call(
        signal_recommendation: recommendation,
        analysis: analysis,
        window_days: @days
      )
      metrics = classification_result[:metrics]
      return unless winner?(metrics)

      {
        signal_recommendation: recommendation,
        symbol: recommendation.symbol,
        recommendation_date: recommendation.recommendation_date,
        source: recommendation.source,
        strategy_type: recommendation.strategy_type,
        theme: recommendation.theme,
        decision: recommendation.decision,
        deterministic_score: metrics[:deterministic_score],
        momentum_score: metrics[:momentum_score],
        breakout_score: metrics[:breakout_score],
        pre_breakout_score: metrics[:pre_breakout_score],
        reward_risk_ratio: metrics[:reward_risk_ratio],
        current_return_pct: metrics[:current_return_pct],
        max_gain_seen_pct: metrics[:max_gain_seen_pct],
        max_drawdown_seen_pct: metrics[:max_drawdown_seen_pct],
        days_tracked: metrics[:days_tracked],
        quote_quality: metrics[:quote_quality],
        starter_candidate: metrics[:starter_candidate],
        classification: classification_result[:classification],
        confidence: classification_result[:confidence],
        classification_reasons: classification_result[:classification_reasons],
        analysis: analysis
      }
    end

    def summary_for(rows)
      {
        total_missed_winners: rows.size,
        high_quality_miss_count: rows.count { |row| row[:classification] == "high_quality_miss" },
        early_move_count: rows.count { |row| row[:classification] == "early_move" },
        noise_count: rows.count { |row| row[:classification] == "noise" }
      }
    end

    def latest_analysis_for(recommendation)
      recommendation.signal_analyses.order(analysis_date: :desc, updated_at: :desc).first
    end

    def winner?(metrics)
      metrics[:max_gain_seen_pct].to_f >= Review::MissedWinnerClassifier::WINNER_THRESHOLD_PCT ||
        metrics[:current_return_pct].to_f >= Review::MissedWinnerClassifier::WINNER_THRESHOLD_PCT
    end

    def normalized_days(days)
      value = days.to_i
      value.positive? ? value : DEFAULT_WINDOW_DAYS
    end
  end
end
