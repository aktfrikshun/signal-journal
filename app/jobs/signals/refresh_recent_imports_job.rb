module Signals
  class RefreshRecentImportsJob < ApplicationJob
    queue_as :default

    def perform
      recommendations = Signals::RecentImportsScope.recommendations
      now = Time.current

      SystemHeartbeat.record_run!(
        "manual_recent_imports_refresh",
        at: now,
        summary: "Refreshing #{recommendations.size} recent imported symbols"
      )

      if recommendations.empty?
        SystemHeartbeat.record_success!(
          "manual_recent_imports_refresh",
          at: now,
          summary: "No recent imported watchlist symbols to refresh",
          metadata: { recent_import_count: 0, updated_symbols: 0, analyzed_count: 0, alert_count: 0, emails_sent: 0 }
        )
        return { updated_symbols: 0, analyzed_count: 0, alert_count: 0, emails_sent: 0 }
      end

      price_result = MarketData::PriceRefreshService.refresh_recommendations(recommendations)
      analyzed_signals = Signals::RecommendationAnalyzer.analyze(
        recommendations: recommendations.map(&:reload),
        quote_quality_summary: price_result[:quote_quality_summary]
      )
      analyses = Signals::AnalysisPersistence.persist!(
        analyzed_signals: analyzed_signals,
        analysis_date: Date.current,
        enqueue_alerts: false
      )
      alerts = Signals::AlertGenerator.call(current_analyses: analyses, triggered_at: now)
      notification_result = if alerts.any?
        Signals::DispatchNotificationsJob.perform_now(alert_ids: alerts.map(&:id))
      else
        { notifications_created: 0, emails_sent: 0 }
      end

      metadata = {
        recent_import_count: recommendations.size,
        monitored_symbols: recommendations.map(&:symbol).uniq,
        updated_symbols: price_result[:updated_symbols],
        analyzed_count: analyses.size,
        alert_count: alerts.size,
        emails_sent: notification_result[:emails_sent]
      }

      SystemHeartbeat.record_success!(
        "manual_recent_imports_refresh",
        at: now,
        summary: "Refreshed #{price_result[:updated_symbols]} and analyzed #{analyses.size} recent imports",
        metadata: metadata
      )

      metadata
    rescue StandardError => e
      SystemHeartbeat.record_failure!(
        "manual_recent_imports_refresh",
        at: Time.current,
        summary: "Recent imports refresh failed: #{e.message}",
        metadata: { error_class: e.class.name }
      )
      raise
    end
  end
end
