module Dashboard
  class OverviewQuery
    DEFAULT_ANALYSIS_LIMIT = 6

    Result = Struct.new(
      :filters,
      :analysis_date,
      :analysis_run_at,
      :latest_price_update_at,
      :pricing_refresh,
      :intraday_monitoring,
      :monitoring_status,
      :chloe_summary,
      :excluded_incomplete_count,
      :top_opportunities,
      :avoid_traps,
      :tactical_trade_setups,
      :compounder_leaders,
      :starter_candidates,
      :recent_alerts,
      :recent_notifications,
      :recent_alert_symbols,
      :emerging_trends,
      :theme_leadership,
      :watchlists,
      :full_signal_rows,
      :total_signals,
      keyword_init: true
    )

    def self.call(filters: {}, queue_stats: nil)
      new(filters:, queue_stats:).call
    end

    def initialize(filters:, queue_stats: nil)
      @filters = filters.to_h.symbolize_keys
      @queue_stats = queue_stats
      @analysis_date = parse_date(@filters[:analysis_date]) || Date.current
    end

    def call
      analyses = filtered_analyses_scope
      rows = analyses.ordered_for_surface.to_a
      recommendations = filtered_recommendations_scope(analyses)
      recent_alerts = recent_alert_rows(analyses)
      brief_builder = Signals::ChloeBriefBuilder.new(analyses: rows)
      structured_payload = brief_builder.structured_payload

      Result.new(
        filters: normalized_filters,
        analysis_date: @analysis_date,
        analysis_run_at: analyses.maximum(:updated_at),
        latest_price_update_at: recommendations.maximum(:latest_price_at),
        pricing_refresh: {
          last_price_refresh_at: PriceSnapshot.maximum(:created_at),
          stale_symbols_remaining: MarketData::PriceRefreshService.stale_symbol_scope(date: @analysis_date).distinct.count(:symbol),
          queue_stats: @queue_stats
        },
        intraday_monitoring: intraday_monitoring_payload,
        monitoring_status: monitoring_status_payload,
        chloe_summary: brief_builder.summary,
        excluded_incomplete_count: rows.count(&:data_incomplete?),
        top_opportunities: top_opportunity_rows(rows, structured_payload),
        avoid_traps: structured_payload[:avoid_traps] || [],
        tactical_trade_setups: tactical_trade_sections(rows),
        compounder_leaders: compounder_sections(rows),
        starter_candidates: starter_candidate_rows(rows),
        recent_alerts: recent_alerts,
        recent_notifications: recent_notification_rows,
        recent_alert_symbols: recent_alerts.filter_map(&:symbol).uniq,
        emerging_trends: emerging_trends_payload(rows),
        theme_leadership: theme_leadership_rows(analyses),
        watchlists: watchlist_rows,
        full_signal_rows: rows,
        total_signals: rows.size
      )
    end

    private

    def normalized_filters
      {
        analysis_date: @analysis_date,
        strategy_group: @filters[:strategy_group].presence,
        strategy_type: @filters[:strategy_type].presence,
        theme: @filters[:theme].presence,
        sub_theme: @filters[:sub_theme].presence,
        recommendation: @filters[:recommendation].presence,
        tier: @filters[:tier].presence,
        entry_timing: @filters[:entry_timing].presence,
        confidence: @filters[:confidence].presence,
        recent_alerts: ActiveModel::Type::Boolean.new.cast(@filters[:recent_alerts]),
        search: @filters[:search].presence
      }
    end

    def filtered_analyses_scope
      scope = SignalAnalysis.for_date(@analysis_date).includes(:signal_recommendation)
      scope = scope.by_strategy_group(@filters[:strategy_group]) if @filters[:strategy_group].present?
      scope = scope.where(strategy_type: @filters[:strategy_type]) if @filters[:strategy_type].present?
      scope = scope.where(theme: @filters[:theme]) if @filters[:theme].present?
      scope = scope.for_sub_theme(@filters[:sub_theme]) if @filters[:sub_theme].present?
      scope = scope.by_recommendation(@filters[:recommendation]) if @filters[:recommendation].present?
      scope = scope.by_tier(@filters[:tier]) if @filters[:tier].present?
      scope = scope.by_entry_timing(@filters[:entry_timing]) if @filters[:entry_timing].present?
      scope = scope.where(confidence: @filters[:confidence]) if @filters[:confidence].present?
      scope = scope.joins(:signal_recommendation).where(signal_recommendations: { source: @filters[:source] }) if @filters[:source].present?
      scope = scope.with_recent_alerts if ActiveModel::Type::Boolean.new.cast(@filters[:recent_alerts])
      scope = apply_search(scope, @filters[:search]) if @filters[:search].present?
      scope
    end

    def filtered_recommendations_scope(analyses)
      SignalRecommendation
        .joins(:signal_analyses)
        .merge(analyses.except(:includes, :preload, :eager_load, :order))
        .distinct
    end

    def apply_search(scope, term)
      query = "%#{term.to_s.strip.upcase}%"
      scope.joins(:signal_recommendation).where(
        "UPPER(signal_recommendations.symbol) LIKE :query OR UPPER(COALESCE(signal_recommendations.theme, '')) LIKE :query OR UPPER(COALESCE(signal_recommendations.sub_theme, '')) LIKE :query",
        query:
      )
    end

    def top_opportunity_rows(rows, structured_payload)
      Array(structured_payload[:top_opportunities]).sort_by do |row|
        [
          tier_priority(row[:tier] || derive_tier(row)),
          confidence_priority(row[:confidence]),
          timing_priority(row[:entry_timing]),
          -row[:ranking_score].to_f,
          row[:symbol].to_s
        ]
      end
    end

    def tactical_trade_sections(rows)
      trade_rows = rows.select { |analysis| analysis.strategy_group == "trade_setup" }
      {
        confirmed_breakouts: trade_rows.select(&:buy_now_eligible?).sort_by { |analysis| -analysis.ranking_score.to_f }.first(DEFAULT_ANALYSIS_LIMIT),
        starter_candidates: trade_rows.select(&:starter_candidate?).sort_by { |analysis| -analysis.pre_breakout_score.to_f }.first(DEFAULT_ANALYSIS_LIMIT),
        watchlist: trade_rows.select { |analysis| analysis.watch_recommendation? && !analysis.starter_candidate? }.sort_by { |analysis| -analysis.ranking_score.to_f }.first(DEFAULT_ANALYSIS_LIMIT)
      }
    end

    def compounder_sections(rows)
      compounder_rows = rows.select { |analysis| analysis.strategy_group == "compounder" }
      {
        trend: compounder_rows.select { |analysis| analysis.strategy_type == "trend_compounder" }.sort_by { |analysis| -analysis.ranking_score.to_f }.first(DEFAULT_ANALYSIS_LIMIT),
        dividend: compounder_rows.select { |analysis| analysis.strategy_type == "dividend_compounder" }.sort_by { |analysis| -analysis.ranking_score.to_f }.first(DEFAULT_ANALYSIS_LIMIT),
        theme_watchlist: compounder_rows.select { |analysis| analysis.strategy_type == "theme_watchlist" }.sort_by { |analysis| -analysis.ranking_score.to_f }.first(DEFAULT_ANALYSIS_LIMIT),
        pullback_ready: compounder_rows.select(&:optimal_entry?).sort_by { |analysis| [-analysis.pullback_quality_score.to_f, -analysis.ranking_score.to_f] }.first(DEFAULT_ANALYSIS_LIMIT)
      }
    end

    def starter_candidate_rows(rows)
      rows
        .select { |analysis| analysis.starter_candidate? || analysis.early_entry? }
        .sort_by { |analysis| [-analysis.pre_breakout_score.to_f, -analysis.ranking_score.to_f, analysis.signal_recommendation.symbol.to_s] }
        .first(DEFAULT_ANALYSIS_LIMIT)
    end

    def intraday_monitoring_payload
      config = Signals::IntradayMonitorConfig.current
      pulse = SystemHeartbeat.find_by(key: "market_pulse")
      last_checked_at = pulse&.last_success_at || SignalIntradayState.maximum(:last_checked_at)

      {
        enabled: config.enabled?,
        interval_minutes: config.interval_minutes,
        analysis_interval_minutes: config.analysis_interval_minutes,
        market_hours_label: config.market_hours_label,
        last_checked_at: last_checked_at,
        last_status: pulse&.status,
        live: last_checked_at.present? && last_checked_at >= (Time.current - (config.interval_minutes * 2).minutes)
      }
    end

    def monitoring_status_payload
      {
        scheduler: heartbeat_payload_for("scheduler_pulse", tolerance_minutes: Signals::IntradayMonitorConfig.current.interval_minutes * 2),
        market_pulse: heartbeat_payload_for("market_pulse", tolerance_minutes: Signals::IntradayMonitorConfig.current.interval_minutes * 2),
        price_refresh: heartbeat_payload_for("price_refresh", tolerance_minutes: Signals::IntradayMonitorConfig.current.interval_minutes * 2),
        analysis_refresh: heartbeat_payload_for("analysis_refresh", tolerance_minutes: Signals::IntradayMonitorConfig.current.analysis_interval_minutes * 2),
        alert_generation: heartbeat_payload_for("alert_generation", tolerance_minutes: Signals::IntradayMonitorConfig.current.analysis_interval_minutes * 2),
        notification_dispatch: heartbeat_payload_for("notification_dispatch", tolerance_minutes: Signals::IntradayMonitorConfig.current.analysis_interval_minutes * 2)
      }
    end

    def recent_alert_rows(analyses)
      SignalAlert
        .active
        .joins(:signal_analysis)
        .merge(analyses.except(:includes, :preload, :eager_load, :order))
        .includes(signal_analysis: :signal_recommendation)
        .recent
        .limit(DEFAULT_ANALYSIS_LIMIT)
    end

    def recent_notification_rows
      SystemNotification.active.recent.limit(DEFAULT_ANALYSIS_LIMIT)
    end

    def watchlist_rows
      Watchlist.active.includes(:signal_recommendations).ordered.limit(DEFAULT_ANALYSIS_LIMIT).map do |watchlist|
        {
          watchlist: watchlist,
          symbol_count: watchlist.signal_recommendations.size,
          stale_count: watchlist.signal_recommendations.count { |signal| signal.latest_price_at.blank? || signal.latest_price_at.to_date < @analysis_date },
          last_analysis_run_at: watchlist.last_analysis_run_at,
          last_price_refresh_at: watchlist.last_price_refresh_at
        }
      end
    end

    def heartbeat_payload_for(key, tolerance_minutes:)
      beat = SystemHeartbeat.find_by(key: key)
      {
        key: key,
        status: beat&.status || "idle",
        summary: beat&.summary,
        last_run_at: beat&.last_run_at,
        last_success_at: beat&.last_success_at,
        last_failure_at: beat&.last_failure_at,
        failure_count: beat&.failure_count.to_i,
        healthy: beat&.last_success_at.present? && beat.last_success_at >= (Time.current - tolerance_minutes.minutes)
      }
    end

    def emerging_trends_payload(rows)
      {
        leading_subthemes: leading_subthemes_rows(rows),
        biggest_movers: biggest_movers_rows(rows),
        opportunity_concentration: opportunity_concentration(rows)
      }
    end

    def leading_subthemes_rows(rows)
      rows
        .group_by { |analysis| analysis.signal_recommendation.sub_theme.presence || "unknown" }
        .map do |sub_theme, analyses|
          next if sub_theme == "unknown"

          {
            sub_theme: sub_theme,
            count: analyses.count { |analysis| analysis.tier.in?(%w[elite strong]) },
            average_ranking_score: average_score_for(analyses)
          }
        end
        .compact
        .sort_by { |row| [-row[:count].to_i, -row[:average_ranking_score].to_f, row[:sub_theme].to_s] }
        .first(DEFAULT_ANALYSIS_LIMIT)
    end

    def biggest_movers_rows(rows)
      rows
        .filter_map do |analysis|
          next if analysis.paper_return_pct.blank?

          {
            symbol: analysis.signal_recommendation.symbol,
            direction: analysis.paper_return_pct.to_f >= 0 ? "up" : "down",
            paper_return_pct: analysis.paper_return_pct.to_f.round(1),
            tier: analysis.tier
          }
        end
        .sort_by { |row| -row[:paper_return_pct].abs }
        .first(DEFAULT_ANALYSIS_LIMIT)
    end

    def opportunity_concentration(rows)
      {
        strategy_groups: rows.group_by(&:strategy_group).transform_values(&:count),
        themes: rows.group_by(&:theme).transform_values(&:count).reject { |key, _| key.blank? || key == "general" },
        sub_themes: rows.group_by { |analysis| analysis.signal_recommendation.sub_theme }.transform_values(&:count).reject { |key, _| key.blank? || key == "unknown" }
      }
    end

    def theme_leadership_rows(analyses)
      analyses
        .except(:includes, :preload, :eager_load)
        .where.not(theme: [nil, "general"])
        .group("signal_analyses.theme")
        .select("signal_analyses.theme AS theme, COUNT(signal_analyses.id) AS signals_count, AVG(signal_analyses.ranking_score) AS average_ranking_score, MAX(signal_analyses.ranking_score) AS top_ranking_score")
        .order(Arel.sql("COUNT(signal_analyses.id) DESC, AVG(signal_analyses.ranking_score) DESC, signal_analyses.theme ASC"))
        .limit(DEFAULT_ANALYSIS_LIMIT)
        .map do |row|
          {
            theme: row.theme,
            signals_count: row.attributes["signals_count"].to_i,
            average_ranking_score: row.attributes["average_ranking_score"].to_f.round(1),
            top_ranking_score: row.attributes["top_ranking_score"].to_f.round(1)
          }
        end
    end

    def average_score_for(analyses)
      return 0 if analyses.empty?

      (analyses.sum { |analysis| analysis.ranking_score.to_f } / analyses.size).round(1)
    end

    def derive_tier(row)
      recommendation = row[:recommendation].to_s
      ranking_score = row[:ranking_score].to_f
      confidence = row[:confidence].to_s
      entry_timing = row[:entry_timing].to_s
      starter_candidate = row[:starter_candidate] == true

      return "discard" if recommendation == "skip" || ranking_score < 45 || confidence == "low" || entry_timing == "late"
      return "elite" if ranking_score >= 85 && confidence == "high" && entry_timing == "optimal" && %w[buy_now watch].include?(recommendation)
      return "strong" if ranking_score >= 70 && entry_timing != "late" && %w[buy_now watch].include?(recommendation)
      return "watchlist" if recommendation == "watch" || starter_candidate || entry_timing == "early"

      "discard"
    end

    def tier_priority(value)
      { "elite" => 0, "strong" => 1, "watchlist" => 2, "discard" => 3 }.fetch(value.to_s, 9)
    end

    def confidence_priority(value)
      { "high" => 0, "medium" => 1, "low" => 2 }.fetch(value.to_s, 9)
    end

    def timing_priority(value)
      { "optimal" => 0, "early" => 1, "late" => 2 }.fetch(value.to_s, 9)
    end

    def parse_date(value)
      return value if value.is_a?(Date)
      return if value.blank?

      Date.parse(value.to_s)
    rescue ArgumentError
      nil
    end
  end
end
