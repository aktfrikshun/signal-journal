module Operations
  class JobStatusQuery
    JOB_KEYS = [
      "scheduler_pulse",
      "market_pulse",
      "price_refresh",
      "analysis_refresh",
      "alert_generation",
      "notification_dispatch",
      "manual_recent_imports_refresh"
    ].freeze

    Result = Struct.new(:rows, :watchlist_breakdown, :next_scheduled_run_at, :recent_import_count, keyword_init: true)

    def self.call
      new.call
    end

    def call
      heartbeats = SystemHeartbeat.where(key: JOB_KEYS).index_by(&:key)

      Result.new(
        rows: JOB_KEYS.map do |key|
          build_row(key, heartbeats[key])
        end,
        watchlist_breakdown: build_watchlist_breakdown(heartbeats["market_pulse"]),
        next_scheduled_run_at: Signals::IntradayMarketClock.next_run_at(from: Time.current),
        recent_import_count: Signals::RecentImportsScope.recommendations.size
      )
    end

    private

    def build_row(key, heartbeat)
      metadata = heartbeat&.metadata_json || {}

      {
        key: key,
        label: key.humanize,
        status: heartbeat&.status || "idle",
        summary: heartbeat&.summary,
        last_run_at: heartbeat&.last_run_at,
        last_success_at: heartbeat&.last_success_at,
        last_failure_at: heartbeat&.last_failure_at,
        failure_count: heartbeat&.failure_count.to_i,
        symbols_processed: symbols_processed_for(key, metadata),
        analyses_run: metadata["analyses_run"] || metadata["analyzed_count"],
        alerts_generated: metadata["alert_count"] || metadata["alerts_generated"] || metadata["full_alerts"] || metadata["intraday_alerts"],
        emails_sent: metadata["emails_sent"],
        notifications_created: metadata["notifications_created"],
        metadata: metadata
      }
    end

    def symbols_processed_for(key, metadata)
      case key
      when "scheduler_pulse", "market_pulse"
        metadata["monitored_count"] || Array(metadata["monitored_symbols"]).size.presence
      when "price_refresh"
        metadata["updated_symbols"]
      when "analysis_refresh"
        metadata["analyzed_count"]
      else
        nil
      end
    end

    def build_watchlist_breakdown(market_pulse_heartbeat)
      monitored_symbols = Array(market_pulse_heartbeat&.metadata_json&.fetch("monitored_symbols", nil)).map(&:to_s)

      Watchlist.active.includes(:signal_recommendations).ordered.map do |watchlist|
        watchlist_symbols = watchlist.signal_recommendations.map(&:symbol).map(&:to_s).uniq
        matched_symbols = watchlist_symbols & monitored_symbols

        {
          watchlist: watchlist,
          total_symbols: watchlist_symbols.size,
          processed_symbols: matched_symbols.size,
          processed_symbol_list: matched_symbols.sort,
          last_price_refresh_at: watchlist.last_price_refresh_at,
          last_analysis_run_at: watchlist.last_analysis_run_at
        }
      end.sort_by do |row|
        [-row[:processed_symbols].to_i, -row[:total_symbols].to_i, row[:watchlist].name.to_s]
      end
    end
  end
end
