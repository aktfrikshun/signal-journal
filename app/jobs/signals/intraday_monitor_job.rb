module Signals
  class IntradayMonitorJob < ApplicationJob
    queue_as :default
    retry_on StandardError, wait: 1.minute, attempts: 3

    def perform(now: Time.current, force: false)
      config = Signals::IntradayMonitorConfig.current
      now = Time.zone.parse(now.to_s) unless now.is_a?(Time)
      SystemHeartbeat.record_run!("scheduler_pulse", at: now, summary: "Scheduler pulse started")

      result = if force || Signals::IntradayMarketClock.within_market_hours?(now, config: config)
        Signals::IntradayMonitor.call(now: now, force_analysis: force)
      else
        closed_market_result(now)
      end

      if result[:status] == "ok"
        SystemHeartbeat.record_success!(
          "scheduler_pulse",
          at: now,
          summary: "Scheduler pulse completed",
          metadata: result.except(:alerts)
        )
      end

      self.class.schedule_next_run!(from: now) if config.enabled?
      result
    rescue StandardError => e
      record_failure(now:, error: e)
      raise
    end

    def self.schedule_next_run!(from: Time.current)
      config = Signals::IntradayMonitorConfig.current
      return unless config.enabled?

      run_at = Signals::IntradayMarketClock.next_run_at(from: from, config: config)
      return if already_scheduled_for?(run_at, tolerance_minutes: config.interval_minutes)

      set(wait_until: run_at).perform_later(now: run_at)
    end

    def self.already_scheduled_for?(target_time, tolerance_minutes:)
      return false unless defined?(Sidekiq::ScheduledSet)

      tolerance = tolerance_minutes.to_i.minutes
      Sidekiq::ScheduledSet.new.any? do |job|
        next false unless job_time_matches?(job, target_time, tolerance)

        payload = job.item
        payload["wrapped"] == name || payload.dig("args", 0, "job_class") == name
      rescue StandardError
        false
      end
    end

    def self.job_time_matches?(job, target_time, tolerance)
      scheduled_time = Time.at(job.score)
      (scheduled_time - target_time).abs <= tolerance
    end

    private

    def closed_market_result(now)
      SystemHeartbeat.record_success!(
        "scheduler_pulse",
        at: now,
        status: "closed_market",
        summary: "Market closed",
        metadata: { market_hours: Signals::IntradayMonitorConfig.current.market_hours_label }
      )
      { status: "closed_market", monitored_count: 0, alert_count: 0, updated_symbols: 0 }
    end

    def record_failure(now:, error:)
      heartbeat = SystemHeartbeat.record_failure!(
        "scheduler_pulse",
        at: now,
        summary: "Scheduler pulse failed: #{error.message}",
        metadata: { error_class: error.class.name }
      )

      notification = Notifications::Publisher.publish_system_event!(
        kind: "scheduler_failure",
        title: "Scheduler pulse failed",
        message: error.message,
        severity: heartbeat.failure_count >= 2 ? "high" : "medium",
        triggered_at: now,
        metadata: { error_class: error.class.name, failure_count: heartbeat.failure_count }
      )

      Signals::DispatchNotificationsJob.perform_later(notification_ids: [notification.id]) if heartbeat.failure_count >= 2
    end
  end
end
