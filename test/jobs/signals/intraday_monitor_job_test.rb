require "test_helper"

class Signals::IntradayMonitorJobTest < ActiveJob::TestCase
  test "monitor job runs the intraday monitor during market hours and reschedules" do
    job_singleton = class << Signals::IntradayMonitor; self; end
    intraday_job_singleton = class << Signals::IntradayMonitorJob; self; end
    config_singleton = class << Signals::IntradayMonitorConfig; self; end

    original_call = Signals::IntradayMonitor.method(:call)
    original_schedule = Signals::IntradayMonitorJob.method(:schedule_next_run!)
    original_config = Signals::IntradayMonitorConfig.method(:current)

    config = Struct.new(:enabled?, :interval_minutes, :timezone, :market_open, :market_close, :market_hours_label, :duplicate_suppression_minutes, :minimum_price_move_pct, :minimum_confidence_levels, :max_symbols).new(
      true, 5, "America/New_York", "09:30", "16:00", "09:30 - 16:00 York", 45, 1.0, %w[high medium], 25
    )

    called = {}
    config_singleton.define_method(:current) { config }
    job_singleton.define_method(:call) do |now:, force_analysis:|
      called[:monitor_now] = now
      called[:force_analysis] = force_analysis
      { status: "ok", monitored_count: 3, alert_count: 1 }
    end
    intraday_job_singleton.define_method(:schedule_next_run!) do |from:|
      called[:scheduled_from] = from
    end

    now = Time.find_zone("America/New_York").parse("2026-04-08 10:00")
    result = Signals::IntradayMonitorJob.perform_now(now: now)

    assert_equal now, called[:monitor_now]
    assert_equal false, called[:force_analysis]
    assert_equal now, called[:scheduled_from]
    assert_equal "ok", result[:status]
  ensure
    job_singleton.define_method(:call, original_call)
    intraday_job_singleton.define_method(:schedule_next_run!, original_schedule)
    config_singleton.define_method(:current, original_config)
  end

  test "monitor job skips monitoring outside market hours" do
    intraday_job_singleton = class << Signals::IntradayMonitorJob; self; end
    original_schedule = Signals::IntradayMonitorJob.method(:schedule_next_run!)
    called = {}

    intraday_job_singleton.define_method(:schedule_next_run!) do |from:|
      called[:scheduled_from] = from
    end

    now = Time.find_zone("America/New_York").parse("2026-04-08 18:00")
    result = Signals::IntradayMonitorJob.perform_now(now: now)

    assert_equal "closed_market", result[:status]
    assert_equal now, called[:scheduled_from]
  ensure
    intraday_job_singleton.define_method(:schedule_next_run!, original_schedule)
  end

  test "monitor job records scheduler failure notification when monitor raises" do
    SystemHeartbeat.delete_all
    SystemNotification.delete_all
    job_singleton = class << Signals::IntradayMonitor; self; end
    intraday_job_singleton = class << Signals::IntradayMonitorJob; self; end
    original_call = Signals::IntradayMonitor.method(:call)
    original_schedule = Signals::IntradayMonitorJob.method(:schedule_next_run!)

    job_singleton.define_method(:call) do |now:, force_analysis:|
      raise "boom"
    end
    intraday_job_singleton.define_method(:schedule_next_run!) { |from:| }

    Signals::IntradayMonitorJob.perform_now(now: Time.find_zone("America/New_York").parse("2026-04-08 10:00"))

    heartbeat = SystemHeartbeat.find_by(key: "scheduler_pulse")
    assert_equal "failed", heartbeat.status
    assert_equal 1, SystemNotification.where(kind: "scheduler_failure").count
  ensure
    job_singleton.define_method(:call, original_call)
    intraday_job_singleton.define_method(:schedule_next_run!, original_schedule)
  end
end
