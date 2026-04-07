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
             :chloe_summary,
             :top_opportunities,
             :tactical_trade_setups,
             :compounder_leaders,
             :theme_leadership,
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
        themes: SignalRecommendation::THEMES,
        sources: SignalRecommendation::SOURCES
      }
    end

    def header_title
      "Signal Journal Dashboard"
    end

    def analysis_timestamp_label
      return "No saved analysis yet" if analysis_run_at.blank?

      analysis_run_at.in_time_zone.strftime("%b %-d, %Y %-I:%M %p")
    end

    def filter_chip_values
      filters.except(:analysis_date).select { |_key, value| value.present? }
    end

    def pricing_queue_stats
      pricing_refresh[:queue_stats]
    end

    def last_price_refresh_at
      pricing_refresh[:last_price_refresh_at]
    end

    def stale_symbols_remaining
      pricing_refresh[:stale_symbols_remaining]
    end
  end
end
