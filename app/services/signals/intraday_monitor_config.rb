module Signals
  class IntradayMonitorConfig
    DEFAULTS = {
      "enabled" => true,
      "interval_minutes" => 5,
      "analysis_interval_minutes" => 10,
      "market_open" => "09:30",
      "market_close" => "16:00",
      "timezone" => "America/New_York",
      "max_symbols" => 40,
      "duplicate_suppression_minutes" => 45,
      "minimum_price_move_pct" => 1.0,
      "minimum_confidence_levels" => ["high", "medium"]
    }.freeze

    def self.current
      @current ||= new
    end

    def initialize
      raw = load_yaml.fetch(Rails.env, {}).deep_stringify_keys
      @settings = DEFAULTS.merge(raw)
    end

    def enabled?
      return false if ENV["SIGNALS_INTRADAY_ENABLED"].present? && !ActiveModel::Type::Boolean.new.cast(ENV["SIGNALS_INTRADAY_ENABLED"])

      ActiveModel::Type::Boolean.new.cast(@settings["enabled"])
    end

    def interval_minutes
      @settings["interval_minutes"].to_i
    end

    def analysis_interval_minutes
      @settings["analysis_interval_minutes"].to_i
    end

    def market_open
      @settings["market_open"].to_s
    end

    def market_close
      @settings["market_close"].to_s
    end

    def timezone
      @settings["timezone"].to_s.presence || "America/New_York"
    end

    def max_symbols
      @settings["max_symbols"].to_i
    end

    def duplicate_suppression_minutes
      @settings["duplicate_suppression_minutes"].to_i
    end

    def minimum_price_move_pct
      @settings["minimum_price_move_pct"].to_f
    end

    def minimum_confidence_levels
      Array(@settings["minimum_confidence_levels"]).map(&:to_s)
    end

    def market_hours_label
      "#{market_open} - #{market_close} #{timezone.split('/').last}"
    end

    private

    def load_yaml
      path = Rails.root.join("config/intraday_monitor.yml")
      return {} unless File.exist?(path)

      YAML.load_file(path, aliases: true) || {}
    end
  end
end
