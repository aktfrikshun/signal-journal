module Dashboard
  class OverviewPresenter
    attr_reader :result

    def initialize(result)
      @result = result
    end

    delegate :filters,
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
             to: :result

    def any_analysis?
      total_signals.positive?
    end

    def filter_options
      {
        strategy_groups: SignalRecommendation::STRATEGY_GROUPS.keys,
        strategy_types: SignalRecommendation::STRATEGY_TYPES,
        themes: distinct_values_for(:theme, fallback: SignalRecommendation::THEMES),
        sub_themes: distinct_values_for(:sub_theme, fallback: SignalRecommendation::SUB_THEMES),
        recommendations: SignalAnalysis.recommendations.keys,
        tiers: SignalAnalysis::TIERS,
        entry_timings: SignalAnalysis::ENTRY_TIMINGS,
        confidences: SignalAnalysis.confidences.keys,
        sources: SignalRecommendation::SOURCES
      }
    end

    def header_title
      "Signal Journal"
    end

    def analysis_timestamp_label
      return "No saved analysis yet" if analysis_run_at.blank?

      analysis_run_at.in_time_zone.strftime("%b %-d, %Y %-I:%M %p")
    end

    def header_subtitle
      parts = []
      parts << "Today's analysis: #{analysis_timestamp_label}"
      parts << "#{total_signals} signals analyzed"
      parts << "#{excluded_incomplete_count} incomplete or downgraded" if excluded_incomplete_count.positive?
      parts.join(" · ")
    end

    def run_narrative
      @run_narrative ||= Dashboard::RunSummaryPresenter.new(
        top_opportunities: top_opportunities,
        starter_candidates: starter_candidates,
        tactical_trade_setups: tactical_trade_setups,
        compounder_leaders: compounder_leaders,
        categorized_traps: categorized_traps,
        excluded_incomplete_count: excluded_incomplete_count
      )
    end

    def watchful_mode?
      run_narrative.watchful_mode?
    end

    def primary_watchlist_rows
      return starter_candidates.first(4) if starter_candidates.any?

      full_signal_rows.select(&:watch_recommendation?).first(4)
    end

    def categorized_traps
      @categorized_traps ||= avoid_traps.map do |row|
        row.merge(
          Dashboard::TrapCategorizer.call(row).transform_keys { |key| :"trap_#{key}" }
        )
      end
    end

    def filter_chip_values
      filters.except(:analysis_date).select { |_key, value| value.present? }
    end

    def recent_alert_symbol?(symbol)
      recent_alert_symbols.include?(symbol.to_s)
    end

    def recent_alert_count
      recent_alerts.size
    end

    def unread_notification_count
      recent_notifications.count(&:read?).zero? ? recent_notifications.count { |notification| !notification.read? } : recent_notifications.count { |notification| !notification.read? }
    end

    def alerts_today_count
      SignalAlert.where("triggered_at >= ?", Time.current.beginning_of_day).count
    end

    def monitoring_healthy?
      monitoring_status.values_at(:scheduler, :market_pulse).all? { |row| row[:healthy] }
    end

    def last_scheduler_pulse_at
      monitoring_status.dig(:scheduler, :last_success_at)
    end

    def last_notification_dispatch_at
      monitoring_status.dig(:notification_dispatch, :last_success_at)
    end

    def pricing_queue_stats
      pricing_refresh[:queue_stats]
    end

    def intraday_live?
      intraday_monitoring[:enabled] && intraday_monitoring[:live]
    end

    def intraday_enabled?
      intraday_monitoring[:enabled]
    end

    def intraday_last_checked_at
      intraday_monitoring[:last_checked_at]
    end

    def last_price_refresh_at
      pricing_refresh[:last_price_refresh_at]
    end

    def stale_symbols_remaining
      pricing_refresh[:stale_symbols_remaining]
    end

    def compact_empty_state_for(section)
      case section.to_s
      when "top_opportunities"
        "No elite opportunities today. The system is in watchful mode."
      when "confirmed_breakouts"
        "No confirmed breakouts matched the current filters."
      when "compounders"
        "No compounder leaders surfaced in this run."
      when "starter_candidates"
        "No early-entry names deserve stalking right now."
      else
        "No names matched this section."
      end
    end

    def generate_brief_path
      return theme_chloe_brief_path(theme: filters[:theme]) if filters[:theme].present?
      return compounders_chloe_brief_path if filters[:strategy_group] == "compounder"

      today_chloe_brief_path
    end

    def score_distribution
      full_signal_rows.group_by(&:tier).transform_values(&:count)
    end

    def trap_distribution
      categorized_traps.group_by { |row| row[:trap_category] }.transform_values(&:count)
    end

    def strategy_group_distribution
      emerging_trends.dig(:opportunity_concentration, :strategy_groups) || {}
    end

    def dominant_theme
      theme_leadership.first&.dig(:theme)
    end

    def leading_subtheme
      emerging_trends[:leading_subthemes].first&.dig(:sub_theme)
    end

    def strongest_compounder_subtheme
      rows = compounder_leaders.values.flatten
      rows.group_by { |analysis| analysis.signal_recommendation.sub_theme.presence || "unknown" }
        .max_by { |_sub_theme, analyses| analyses.sum { |analysis| analysis.compounder_score.to_f } }&.first
    end

    def pullback_ready_compounders_count
      Array(compounder_leaders[:pullback_ready]).size
    end

    def show_compounder_return_columns?
      return true if filters[:strategy_group] == "compounder"
      return true if filters[:strategy_type].in?(%w[trend_compounder dividend_compounder theme_watchlist])

      false
    end

    private

    def distinct_values_for(column, fallback:)
      values = if SignalRecommendation.column_names.include?(column.to_s)
        SignalRecommendation.where.not(column => [nil, ""]).distinct.order(column).pluck(column)
      else
        []
      end

      (Array(fallback) + values).compact.map(&:to_s).uniq
    end

    include Rails.application.routes.url_helpers
  end
end
