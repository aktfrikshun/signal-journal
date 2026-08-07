require "test_helper"

class Signals::IntradayMarketClockTest < ActiveSupport::TestCase
  test "identifies market hours in eastern time and computes next run" do
    config = Signals::IntradayMonitorConfig.current
    clock = Signals::IntradayMarketClock.new(config: config)

    inside = Time.find_zone(config.timezone).parse("2026-04-08 10:15")
    before_open = Time.find_zone(config.timezone).parse("2026-04-08 08:45")
    after_close = Time.find_zone(config.timezone).parse("2026-04-08 16:30")

    assert clock.within_market_hours?(inside)
    assert_not clock.within_market_hours?(before_open)
    assert_not clock.within_market_hours?(after_close)
    assert_equal Time.find_zone(config.timezone).parse("2026-04-08 09:30"), clock.next_run_at(from: before_open)
    assert_equal inside + config.interval_minutes.minutes, clock.next_run_at(from: inside)
  end
end
