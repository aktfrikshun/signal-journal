module Signals
  class CompounderUniverseSync
    def self.call(date: Date.current, universe: Signals::CompounderUniverse.new)
      new(date:, universe:).call
    end

    def initialize(date:, universe:)
      @date = date
      @universe = universe
    end

    def call
      synced = @universe.entries.map do |entry|
        sync_entry(entry)
      end

      {
        synced_count: synced.size,
        symbols: synced.map(&:symbol),
        recommendations: synced
      }
    end

    private

    def sync_entry(entry)
      recommendation = SignalRecommendation.find_or_initialize_by(
        symbol: entry.symbol,
        recommendation_date: @date,
        source: entry.source
      )

      recommendation.assign_attributes(
        strategy_type: entry.strategy_type,
        theme: entry.theme,
        sub_theme: entry.sub_theme,
        asset_intensity_score: entry.asset_intensity_score || recommendation.asset_intensity_score,
        sector: entry.sector.presence || recommendation.sector,
        industry: entry.industry.presence || recommendation.industry,
        thesis: recommendation.thesis.presence || entry.notes,
        status: recommendation.status.presence || "watching"
      )
      recommendation.decision ||= "watch" if recommendation.respond_to?(:decision) && recommendation.decision.blank?
      recommendation.save!
      recommendation
    end
  end
end
