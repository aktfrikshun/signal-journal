module Signals
  class IntradayMonitor
    def self.call(now: Time.current, force_analysis: false)
      new(now: now, force_analysis: force_analysis).call
    end

    def initialize(now:, force_analysis:)
      @now = now
      @config = Signals::IntradayMonitorConfig.current
      @force_analysis = force_analysis
    end

    def call
      return disabled_result unless @config.enabled?
      return closed_market_result unless market_clock.within_market_hours?(@now)

      analyses = monitored_analyses
      recommendations = analyses.map(&:signal_recommendation).uniq
      recommendations = fallback_recommendations if recommendations.empty?
      SystemHeartbeat.record_run!("market_pulse", at: @now, summary: "Refreshing #{recommendations.size} monitored symbols")
      price_result = MarketData::PriceRefreshService.refresh_recommendations(recommendations)
      record_component_success("price_refresh", summary: "Updated #{price_result[:updated_symbols]} symbols", metadata: price_result.slice(:updated_symbols, :quote_resolution_stats, :quote_quality_summary))

      current_analyses = analyses
      full_alerts = []

      if analysis_refresh_due?
        compounder_recommendations = recommendations.select { |rec| rec.strategy_group == "compounder" }
        enrichment_result = if compounder_recommendations.any?
          MarketData::CompounderEnrichmentService.call(recommendations: compounder_recommendations)
        else
          { updated_count: 0 }
        end

        analyzed_signals = Signals::RecommendationAnalyzer.analyze(
          recommendations: recommendations.map(&:reload),
          quote_quality_summary: price_result[:quote_quality_summary]
        )
        current_analyses = Signals::AnalysisPersistence.persist!(
          analyzed_signals: analyzed_signals,
          analysis_date: Date.current,
          enqueue_alerts: false
        )
        full_alerts = Signals::AlertGenerator.call(current_analyses: current_analyses, triggered_at: @now)
        record_component_success(
          "analysis_refresh",
          summary: "Analyzed #{current_analyses.size} symbols",
          metadata: {
            analyzed_count: current_analyses.size,
            enriched_count: enrichment_result[:updated_count],
            alerts_generated: full_alerts.size
          }
        )
      end

      transitions = build_transitions(current_analyses)
      intraday_alerts = Signals::AlertGenerator.call_intraday(
        transitions: transitions,
        triggered_at: @now,
        duplicate_suppression_minutes: @config.duplicate_suppression_minutes
      )
      record_component_success("alert_generation", summary: "Generated #{full_alerts.size + intraday_alerts.size} alerts", metadata: { full_alerts: full_alerts.size, intraday_alerts: intraday_alerts.size })

      notification_result = notification_result_for(full_alerts:, intraday_alerts:)
      record_component_success("notification_dispatch", summary: "Created #{notification_result[:notifications_created]} notifications", metadata: notification_result)
      result = {
        status: "ok",
        monitored_symbols: recommendations.map(&:symbol),
        monitored_count: recommendations.size,
        updated_symbols: price_result[:updated_symbols],
        alert_count: full_alerts.size + intraday_alerts.size,
        alerts: full_alerts + intraday_alerts,
        analyses_run: current_analyses.size,
        emails_sent: notification_result[:emails_sent]
      }
      SystemHeartbeat.record_success!("market_pulse", at: @now, summary: pulse_summary(result), metadata: result.except(:alerts))
      Rails.logger.info("Signals::IntradayMonitor cycle=#{result.except(:alerts).to_json}")
      result
    rescue StandardError => e
      SystemHeartbeat.record_failure!("market_pulse", at: @now, summary: "Market pulse failed: #{e.message}", metadata: { error_class: e.class.name })
      raise
    end

    private

    def monitored_analyses
      Signals::MonitoredUniverse.call(date: latest_analysis_date, limit: @config.max_symbols)
    end

    def fallback_recommendations
      SignalRecommendation
        .watchlisted
        .where(strategy_type: SignalRecommendation::STRATEGY_TYPES)
        .order(recommendation_date: :desc, updated_at: :desc)
        .limit(@config.max_symbols)
        .to_a
    end

    def build_transitions(analyses)
      analyses.filter_map do |analysis|
        recommendation = analysis.signal_recommendation.reload
        next if recommendation.last_price.blank?

        previous_state = SignalIntradayState.find_by(signal_recommendation_id: recommendation.id)
        evaluation = Signals::IntradayStateEvaluator.call(
          analysis: analysis,
          previous_state: previous_state,
          minimum_price_move_pct: @config.minimum_price_move_pct
        )

        state = previous_state || SignalIntradayState.new(signal_recommendation: recommendation)
        state.assign_attributes(evaluation[:state_attributes])
        state.last_alert_hash = digest_alerts(evaluation[:events])
        state.save!

        {
          analysis: analysis,
          previous_state: previous_state,
          current_state: state,
          events: evaluation[:events]
        }
      end
    end

    def digest_alerts(events)
      payload = Array(events).map { |event| "#{event[:alert_type]}:#{event[:message]}" }.sort.join("|")
      Digest::SHA1.hexdigest(payload)
    end

    def latest_analysis_date
      SignalAnalysis.maximum(:analysis_date) || Date.current
    end

    def analysis_refresh_due?
      return true if @force_analysis

      heartbeat = SystemHeartbeat.find_by(key: "analysis_refresh")
      heartbeat.blank? || heartbeat.last_success_at.blank? || heartbeat.last_success_at <= (@now - @config.analysis_interval_minutes.minutes)
    end

    def notification_result_for(full_alerts:, intraday_alerts:)
      alert_ids = (full_alerts + intraday_alerts).map(&:id)
      return { notifications_created: 0, emails_sent: 0 } if alert_ids.empty?

      Signals::DispatchNotificationsJob.perform_now(alert_ids: alert_ids)
    end

    def pulse_summary(result)
      "Pulse ok: #{result[:updated_symbols]} prices, #{result[:analyses_run]} analyses, #{result[:alert_count]} alerts, #{result[:emails_sent]} emails"
    end

    def record_component_success(key, summary:, metadata:)
      SystemHeartbeat.record_success!(key, at: @now, summary: summary, metadata: metadata)
    end

    def market_clock
      @market_clock ||= Signals::IntradayMarketClock.new(config: @config)
    end

    def disabled_result
      SystemHeartbeat.record_success!("market_pulse", at: @now, status: "disabled", summary: "Intraday monitoring disabled", metadata: {})
      { monitored_symbols: [], monitored_count: 0, updated_symbols: 0, alert_count: 0, alerts: [], status: "disabled" }
    end

    def closed_market_result
      SystemHeartbeat.record_success!("market_pulse", at: @now, status: "closed_market", summary: "Market closed", metadata: {})
      { monitored_symbols: [], monitored_count: 0, updated_symbols: 0, alert_count: 0, alerts: [], status: "closed_market" }
    end
  end
end
