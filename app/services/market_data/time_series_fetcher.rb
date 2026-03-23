module MarketData
  class TimeSeriesFetcher
    def self.fetch(symbol, provider_override: nil, outputsize: 30)
      provider = provider_override.presence || ENV["MARKET_DATA_PROVIDER"].presence || "stub"

      case provider.to_s
      when "twelvedata"
        Providers::TwelveDataTimeSeriesProvider.new.fetch(symbol, outputsize: outputsize)
      else
        {
          symbol: symbol.to_s.upcase,
          provider: provider,
          candles: [],
          unavailable_reason: "time_series_unavailable_for_provider"
        }
      end
    rescue StandardError => e
      Rails.logger.warn("TimeSeriesFetcher: symbol=#{symbol} provider=#{provider} error=#{e.message}")
      {
        symbol: symbol.to_s.upcase,
        provider: provider,
        candles: [],
        unavailable_reason: e.message
      }
    end
  end
end
