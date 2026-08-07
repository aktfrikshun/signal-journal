require "yaml"

module Signals
  class CompounderUniverse
    Entry = Struct.new(
      :symbol,
      :source,
      :strategy_type,
      :theme,
      :sub_theme,
      :active,
      :notes,
      :sector,
      :industry,
      :asset_intensity_score,
      keyword_init: true
    )

    CONFIG_PATH = Rails.root.join("config/compounder_universe.yml")

    def self.entries(active_only: true)
      new.entries(active_only: active_only)
    end

    def self.find(symbol)
      new.find(symbol)
    end

    def entries(active_only: true)
      all = candidates.map { |row| build_entry(row) }
      active_only ? all.select(&:active) : all
    end

    def find(symbol)
      entries(active_only: false).find { |entry| entry.symbol == symbol.to_s.upcase }
    end

    private

    def candidates
      config.fetch("candidates", [])
    end

    def config
      @config ||= begin
        raw = YAML.safe_load_file(CONFIG_PATH, aliases: true) || {}
        env_config = raw.fetch(Rails.env, {})
        default_config = raw.fetch("default", {})
        default_config.deep_merge(env_config)
      end
    end

    def build_entry(row)
      Entry.new(
        symbol: row.fetch("symbol").to_s.upcase,
        source: row.fetch("source", "ThemeWatch"),
        strategy_type: row.fetch("strategy_type", "trend_compounder"),
        theme: row.fetch("theme", "general"),
        sub_theme: row.fetch("sub_theme", "unknown"),
        active: row.fetch("active", true),
        notes: row["notes"],
        sector: row["sector"],
        industry: row["industry"],
        asset_intensity_score: row["asset_intensity_score"]
      )
    end
  end
end
