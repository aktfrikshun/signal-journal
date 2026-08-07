module Watchlists
  class AnalysisQuery
    Result = Struct.new(
      :watchlist,
      :analysis_date,
      :rows,
      :member_rows,
      :summary_counts,
      :last_analysis_run_at,
      :last_price_refresh_at,
      :filters,
      keyword_init: true
    )

    def self.call(watchlist:, filters: {})
      new(watchlist:, filters:).call
    end

    def initialize(watchlist:, filters:)
      @watchlist = watchlist
      @filters = filters.to_h.symbolize_keys
      @analysis_date = parse_date(@filters[:analysis_date]) || watchlist.last_analysis_run_at&.to_date || Date.current
    end

    def call
      rows = filtered_scope.includes(:signal_recommendation).ordered_for_surface.to_a
      member_rows = build_member_rows(rows)

      Result.new(
        watchlist: @watchlist,
        analysis_date: @analysis_date,
        rows: rows,
        member_rows: member_rows,
        summary_counts: rows.group_by { |analysis| recommendation_bucket(analysis) }.transform_values(&:count),
        last_analysis_run_at: @watchlist.last_analysis_run_at,
        last_price_refresh_at: @watchlist.last_price_refresh_at,
        filters: normalized_filters
      )
    end

    private

    def filtered_scope
      scope = @watchlist.analyses_scope(date: @analysis_date)
      scope = scope.where(strategy_type: @filters[:strategy_type]) if @filters[:strategy_type].present?
      scope = filter_by_action_bucket(scope, @filters[:recommendation]) if @filters[:recommendation].present?
      scope = scope.where("signal_analyses.metadata LIKE ?", "%\"quote_quality\":\"#{@filters[:quote_quality]}\"%") if @filters[:quote_quality].present?
      scope
    end

    def recommendation_bucket(analysis)
      display_recommendation = analysis.display_recommendation.to_s
      return "buy" if display_recommendation.in?(%w[buy_now accumulate strong_compounder])
      return "hold" if display_recommendation.in?(%w[watch starter_candidate])

      "sell"
    end

    def normalized_filters
      {
        analysis_date: @analysis_date,
        strategy_type: @filters[:strategy_type].presence,
        recommendation: @filters[:recommendation].presence,
        quote_quality: @filters[:quote_quality].presence
      }
    end

    def build_member_rows(rows)
      analyses_by_signal_id = rows.index_by(&:signal_recommendation_id)

      @watchlist.watchlist_memberships
        .includes(:signal_recommendation)
        .map do |membership|
          signal = membership.signal_recommendation
          analysis = analyses_by_signal_id[signal.id]

          {
            membership: membership,
            signal: signal,
            analysis: analysis,
            action_bucket: analysis.present? ? recommendation_bucket(analysis) : "unscored",
            ranking_score: analysis&.ranking_score,
            quote_quality: analysis&.metadata_json&.fetch("quote_quality", nil).presence || "unknown"
          }
        end
        .sort_by do |row|
          [
            member_sort_priority(row[:action_bucket]),
            -(row[:ranking_score] || -1).to_f,
            row[:signal].symbol.to_s
          ]
        end
    end

    def member_sort_priority(bucket)
      case bucket.to_s
      when "buy"
        0
      when "hold"
        1
      when "sell"
        2
      else
        3
      end
    end

    def filter_by_action_bucket(scope, bucket)
      case bucket.to_s
      when "buy"
        scope.where(
          "signal_analyses.recommendation = :buy_now OR (signal_analyses.strategy_type = :trend_compounder AND signal_analyses.recommendation = :watch) OR (signal_analyses.strategy_type = :dividend_compounder AND signal_analyses.recommendation = :buy_now)",
          buy_now: "buy_now",
          trend_compounder: "trend_compounder",
          dividend_compounder: "dividend_compounder",
          watch: "watch"
        )
      when "hold"
        scope.where(
          "signal_analyses.recommendation = :watch AND signal_analyses.strategy_type NOT IN (:trend_compounder)",
          watch: "watch",
          trend_compounder: "trend_compounder"
        )
      when "sell"
        scope.where(recommendation: "skip")
      else
        scope
      end
    end

    def parse_date(value)
      return if value.blank?

      Date.parse(value.to_s)
    rescue ArgumentError
      nil
    end
  end
end
