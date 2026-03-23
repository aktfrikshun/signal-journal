module MarketData
  module Providers
    class AlphaVantageProvider < BaseHttpProvider
      API_URL = "https://www.alphavantage.co/query".freeze

      def initialize(api_key: ENV["ALPHA_VANTAGE_API_KEY"])
        @api_key = api_key
      end

      def fetch(symbol)
        requested_symbol = symbol.to_s.upcase
        api_key = require_api_key!(@api_key, "ALPHA_VANTAGE_API_KEY")
        payload = request_json("#{API_URL}?function=GLOBAL_QUOTE&symbol=#{requested_symbol}&apikey=#{api_key}")
        quote = payload["Global Quote"] || {}

        if payload["Error Message"].present? || payload["Note"].present?
          raise ProviderError, payload["Error Message"].presence || payload["Note"]
        end

        price = decimal_value(quote["05. price"])
        raise ProviderError, "Alpha Vantage quote did not include a usable price for #{requested_symbol}" if price.blank?

        {
          symbol: quote["01. symbol"].presence || requested_symbol,
          price: price,
          day_high: decimal_value(quote["03. high"]),
          day_low: decimal_value(quote["04. low"]),
          volume: integer_value(quote["06. volume"]),
          as_of: parsed_time(quote["07. latest trading day"]),
          provider: "alpha_vantage",
          fallback_used: false,
          quote_quality: "ok",
          warnings: []
        }
      end
    end
  end
end
