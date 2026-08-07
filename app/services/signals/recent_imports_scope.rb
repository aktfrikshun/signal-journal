module Signals
  class RecentImportsScope
    DEFAULT_WINDOW = 12.hours

    def self.recommendations(window: DEFAULT_WINDOW)
      new(window: window).recommendations
    end

    def initialize(window:)
      @window = window
    end

    def recommendations
      SignalRecommendation
        .watchlisted
        .where("signal_recommendations.created_at >= ?", Time.current - @window)
        .where.not(source: "Manual")
        .order(created_at: :desc, recommendation_date: :desc)
        .to_a
    end
  end
end
