module Signals
  class ThemePolicy
    # Theme influence stays additive for now so existing ranking behavior remains
    # stable. The policy returns a single `theme_alignment_score` that downstream
    # analyzers can add as a modest boost or penalty.
    POWER_THEMES = %w[power_demand grid_infrastructure asset_ownership].freeze
    BONUS_SUB_THEMES = %w[transmission utility electrification storage nuclear nuclear_fuel].freeze

    def self.score(recommendation)
      new(recommendation).score
    end

    def initialize(recommendation)
      @recommendation = recommendation
    end

    def score
      score = 0
      score += 15 if POWER_THEMES.include?(@recommendation.theme)
      score += 10 if BONUS_SUB_THEMES.include?(@recommendation.sub_theme)
      score += 10 if @recommendation.asset_intensity_score.to_i >= 2
      score -= 5 if weak_asset_ownership_alignment?
      score.clamp(-10, 35)
    end

    private

    def weak_asset_ownership_alignment?
      @recommendation.theme == "asset_ownership" && @recommendation.asset_intensity_score.to_i.zero?
    end
  end
end
