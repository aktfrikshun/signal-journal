module Signals
  class IntradayMarketClock
    def self.within_market_hours?(time = Time.current, config: Signals::IntradayMonitorConfig.current)
      new(config: config).within_market_hours?(time)
    end

    def self.next_run_at(from: Time.current, config: Signals::IntradayMonitorConfig.current)
      new(config: config).next_run_at(from: from)
    end

    def initialize(config:)
      @config = config
    end

    def within_market_hours?(time)
      local_time = time.in_time_zone(@config.timezone)
      local_time.between?(market_open_at(local_time.to_date), market_close_at(local_time.to_date))
    end

    def next_run_at(from:)
      local_time = from.in_time_zone(@config.timezone)

      if within_market_hours?(from)
        return local_time + @config.interval_minutes.minutes
      end

      if local_time < market_open_at(local_time.to_date)
        market_open_at(local_time.to_date)
      else
        market_open_at(local_time.to_date + 1.day)
      end
    end

    private

    def market_open_at(date)
      parse_clock(date, @config.market_open)
    end

    def market_close_at(date)
      parse_clock(date, @config.market_close)
    end

    def parse_clock(date, value)
      Time.use_zone(@config.timezone) do
        Time.zone.parse("#{date} #{value}")
      end
    end
  end
end
