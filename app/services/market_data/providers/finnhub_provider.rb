module MarketData
  module Providers
    class FinnhubProvider < BaseHttpProvider
      API_URL = "https://finnhub.io/api/v1/quote".freeze

      def initialize(api_key: ENV["FINNHUB_API_KEY"])
        @api_key = api_key
      end

      def fetch(symbol)
        requested_symbol = symbol.to_s.upcase
        api_key = require_api_key!(@api_key, "FINNHUB_API_KEY")
        payload = request_json("#{API_URL}?symbol=#{requested_symbol}&token=#{api_key}")

        price = decimal_value(payload["c"])
        raise ProviderError, "Finnhub quote did not include a usable price for #{requested_symbol}" if price.blank? || price.zero?

        {
          symbol: requested_symbol,
          price: price,
          day_high: decimal_value(payload["h"]),
          day_low: decimal_value(payload["l"]),
          volume: nil,
          as_of: parsed_unix_time(payload["t"]),
          provider: "finnhub",
          fallback_used: false,
          quote_quality: "ok",
          warnings: []
        }
      end
    end
  end
end
