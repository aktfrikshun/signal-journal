module MarketData
  module Providers
    class TwelveDataFundamentalsProvider < BaseHttpProvider
      PROFILE_URL = "https://api.twelvedata.com/profile".freeze
      STATISTICS_URL = "https://api.twelvedata.com/statistics".freeze

      def initialize(api_key: ENV["TWELVEDATA_API_KEY"])
        @api_key = api_key
      end

      def fetch_profile(symbol)
        requested_symbol = symbol.to_s.upcase
        payload = request_endpoint(PROFILE_URL, requested_symbol)

        {
          symbol: requested_symbol,
          name: payload["name"],
          sector: payload["sector"],
          industry: payload["industry"],
          exchange: payload["exchange"],
          currency: payload["currency"],
          country: payload["country"],
          provider: "twelvedata"
        }
      rescue ProviderError => e
        {
          symbol: requested_symbol,
          provider: "twelvedata",
          error: e.message
        }
      end

      def fetch_statistics(symbol)
        requested_symbol = symbol.to_s.upcase
        payload = request_endpoint(STATISTICS_URL, requested_symbol)

        {
          symbol: requested_symbol,
          market_cap: decimal_from(payload, %w[statistics market_cap], %w[market_cap]),
          payout_ratio: decimal_from(payload, %w[statistics payout_ratio], %w[payout_ratio]),
          dividend_yield: decimal_from(payload, %w[statistics dividend_yield], %w[dividend_yield]),
          provider: "twelvedata"
        }
      rescue ProviderError => e
        {
          symbol: requested_symbol,
          provider: "twelvedata",
          error: e.message
        }
      end

      private

      def request_endpoint(base_url, symbol)
        api_key = require_api_key!(@api_key, "TWELVEDATA_API_KEY")
        url = "#{base_url}?symbol=#{symbol}&apikey=#{api_key}"
        status_code, payload, body = request_json_response(url)
        raise build_http_error(status_code, body) unless status_code.between?(200, 299)
        raise ProviderError, payload["message"].presence || "Twelve Data fundamentals request failed" if payload_error?(payload)

        payload
      end

      def payload_error?(payload)
        payload.is_a?(Hash) && (
          payload["status"].to_s.casecmp("error").zero? ||
          payload["code"].present?
        )
      end

      def decimal_from(payload, *paths)
        paths.each do |path|
          value = nested_fetch(payload, path)
          decimal = decimal_value(value)
          return decimal.to_f if decimal.present?
        end

        nil
      end

      def nested_fetch(payload, path)
        Array(path).reduce(payload) do |memo, key|
          memo.is_a?(Hash) ? memo[key] : nil
        end
      end
    end
  end
end
