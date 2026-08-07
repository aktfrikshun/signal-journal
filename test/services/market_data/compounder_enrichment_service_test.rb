require "test_helper"

class MarketData::CompounderEnrichmentServiceTest < ActiveSupport::TestCase
  class FakeFundamentalsProvider
    def fetch_profile(_symbol)
      { sector: "Utilities", industry: "Regulated Electric" }
    end

    def fetch_statistics(_symbol)
      { payout_ratio: 58.0, dividend_yield: 2.9 }
    end
  end

  class FakeDividendsProvider
    def fetch(_symbol)
      {
        dividends: [
          { ex_date: Date.new(2023, 3, 1), amount: 1.0 },
          { ex_date: Date.new(2024, 3, 1), amount: 1.1 },
          { ex_date: Date.new(2025, 3, 1), amount: 1.2 }
        ]
      }
    end
  end

  class FakeTimeSeriesFetcher
    def self.fetch(_symbol, outputsize: 800)
      closes = (1..800).map { |day| 50 + (day * 0.1) }
      {
        provider: "twelvedata",
        candles: closes.each_with_index.map do |close, index|
          {
            timestamp: (Date.current - (800 - index).days).to_time,
            close: close
          }
        end
      }
    end
  end

  setup do
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  test "enriches compounder recommendations with sector dividend and return data" do
    recommendation = SignalRecommendation.create!(
      symbol: "NEE",
      source: "Manual",
      recommendation_date: Date.current,
      status: "watching",
      strategy_type: "dividend_compounder",
      theme: "utility_scale_energy",
      sub_theme: "utility",
      last_price: 80,
      latest_price_at: Time.current
    )

    result = MarketData::CompounderEnrichmentService.call(
      recommendations: [recommendation],
      fundamentals_provider: FakeFundamentalsProvider.new,
      dividends_provider: FakeDividendsProvider.new,
      time_series_fetcher: FakeTimeSeriesFetcher
    )

    recommendation.reload

    assert_equal 1, result[:updated_count]
    assert_equal "Utilities", recommendation.sector
    assert_equal "Regulated Electric", recommendation.industry
    assert_equal 58.0, recommendation.payout_ratio.to_f
    assert_equal 2.9, recommendation.dividend_yield.to_f
    assert_equal 3, recommendation.dividend_growth_years
    assert recommendation.price_return_1y.present?
    assert recommendation.total_return_3y.present?
  end
end
