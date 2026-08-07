module MarketData
  class CompounderEnrichmentService
    TRADING_DAYS_1Y = 252
    TRADING_DAYS_3Y = 756

    def self.call(recommendations:, universe: Signals::CompounderUniverse.new, fundamentals_provider: MarketData::Providers::TwelveDataFundamentalsProvider.new, dividends_provider: MarketData::Providers::TwelveDataDividendsProvider.new, time_series_fetcher: MarketData::TimeSeriesFetcher)
      new(
        recommendations: recommendations,
        universe: universe,
        fundamentals_provider: fundamentals_provider,
        dividends_provider: dividends_provider,
        time_series_fetcher: time_series_fetcher
      ).call
    end

    def initialize(recommendations:, universe:, fundamentals_provider:, dividends_provider:, time_series_fetcher:)
      @recommendations = Array(recommendations).compact
      @universe = universe
      @fundamentals_provider = fundamentals_provider
      @dividends_provider = dividends_provider
      @time_series_fetcher = time_series_fetcher
    end

    def call
      updated = @recommendations.map { |recommendation| enrich_recommendation(recommendation) }

      {
        updated_count: updated.size,
        symbols: updated.map(&:symbol)
      }
    end

    private

    def enrich_recommendation(recommendation)
      universe_entry = @universe.find(recommendation.symbol)
      profile = @fundamentals_provider.fetch_profile(recommendation.symbol)
      statistics = @fundamentals_provider.fetch_statistics(recommendation.symbol)
      dividend_result = @dividends_provider.fetch(recommendation.symbol)
      time_series = @time_series_fetcher.fetch(recommendation.symbol, outputsize: 800)
      return_metrics = derive_return_metrics(time_series)
      dividend_metrics = derive_dividend_metrics(dividend_result[:dividends], recommendation, statistics)

      recommendation.update!(
        sector: profile[:sector].presence || universe_entry&.sector || recommendation.sector,
        industry: profile[:industry].presence || universe_entry&.industry || recommendation.industry,
        payout_ratio: statistics[:payout_ratio].presence || recommendation.payout_ratio,
        dividend_yield: dividend_metrics[:dividend_yield].presence || recommendation.dividend_yield,
        dividend_growth_rate: dividend_metrics[:dividend_growth_rate].presence || recommendation.dividend_growth_rate,
        dividend_growth_years: dividend_metrics[:dividend_growth_years].presence || recommendation.dividend_growth_years,
        price_return_1y: return_metrics[:price_return_1y].presence || recommendation.price_return_1y,
        price_return_3y: return_metrics[:price_return_3y].presence || recommendation.price_return_3y,
        total_return_1y: total_return(return_metrics[:price_return_1y], dividend_metrics[:dividend_yield], years: 1) || recommendation.total_return_1y,
        total_return_3y: total_return(return_metrics[:price_return_3y], dividend_metrics[:dividend_yield], years: 3) || recommendation.total_return_3y,
        fundamentals_refreshed_at: Time.current,
        dividend_data_refreshed_at: Time.current
      )

      recommendation
    end

    def derive_return_metrics(time_series)
      closes = Array(time_series[:candles]).filter_map { |candle| candle[:close]&.to_f }
      current_close = closes.last

      {
        price_return_1y: percentage_change(current_close, close_n_periods_ago(closes, TRADING_DAYS_1Y)),
        price_return_3y: percentage_change(current_close, close_n_periods_ago(closes, TRADING_DAYS_3Y))
      }
    end

    def derive_dividend_metrics(dividends, recommendation, statistics)
      annual_amounts = dividends.group_by { |row| row[:ex_date].year }.transform_values { |rows| rows.sum { |row| row[:amount].to_f } }
      ordered_years = annual_amounts.keys.sort
      trailing_annual_dividend = annual_amounts[ordered_years.last].to_f
      current_price = recommendation.last_price.to_f

      {
        dividend_yield: statistics[:dividend_yield].presence || derive_dividend_yield(trailing_annual_dividend, current_price),
        dividend_growth_rate: derive_dividend_growth_rate(annual_amounts, ordered_years),
        dividend_growth_years: trailing_growth_years(annual_amounts, ordered_years)
      }
    end

    def derive_dividend_yield(annual_dividend, current_price)
      return nil if annual_dividend.to_f <= 0 || current_price.to_f <= 0

      (((annual_dividend / current_price) * 100).round(2)).to_f
    end

    def derive_dividend_growth_rate(annual_amounts, years)
      return nil if years.size < 2

      first_year = years.first
      last_year = years.last
      first_amount = annual_amounts[first_year].to_f
      last_amount = annual_amounts[last_year].to_f
      periods = last_year - first_year
      return nil if first_amount <= 0 || last_amount <= 0 || periods <= 0

      ((((last_amount / first_amount)**(1.0 / periods)) - 1.0) * 100).round(2)
    end

    def trailing_growth_years(annual_amounts, years)
      return nil if years.empty?

      streak = 0
      years.reverse_each.each_cons(2) do |later, earlier|
        later_amount = annual_amounts[later].to_f
        earlier_amount = annual_amounts[earlier].to_f
        break unless later_amount.positive? && earlier_amount.positive? && later_amount >= earlier_amount

        streak += 1
      end
      streak.positive? ? streak + 1 : (annual_amounts[years.last].to_f.positive? ? 1 : nil)
    end

    def total_return(price_return, dividend_yield, years:)
      return nil if price_return.blank?

      (price_return.to_f + (dividend_yield.to_f * years.to_i)).round(2)
    end

    def close_n_periods_ago(closes, periods)
      return nil if closes.size < periods

      closes[-periods]
    end

    def percentage_change(current_value, prior_value)
      return nil if current_value.blank? || prior_value.blank? || prior_value.to_f.zero?

      (((current_value.to_f - prior_value.to_f) / prior_value.to_f) * 100).round(2)
    end
  end
end
