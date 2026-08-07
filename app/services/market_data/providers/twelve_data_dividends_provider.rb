module MarketData
  module Providers
    class TwelveDataDividendsProvider < BaseHttpProvider
      API_URL = "https://api.twelvedata.com/dividends".freeze

      def initialize(api_key: ENV["TWELVEDATA_API_KEY"])
        @api_key = api_key
      end

      def fetch(symbol, outputsize: 120)
        requested_symbol = symbol.to_s.upcase
        payload = request_payload(requested_symbol, outputsize:)
        values = Array(payload["dividends"] || payload["values"] || payload["data"])

        {
          symbol: requested_symbol,
          provider: "twelvedata",
          dividends: normalize_dividends(values),
          error: nil
        }
      rescue ProviderError => e
        {
          symbol: requested_symbol,
          provider: "twelvedata",
          dividends: [],
          error: e.message
        }
      end

      private

      def request_payload(symbol, outputsize:)
        api_key = require_api_key!(@api_key, "TWELVEDATA_API_KEY")
        url = "#{API_URL}?symbol=#{symbol}&outputsize=#{outputsize}&apikey=#{api_key}"
        status_code, payload, body = request_json_response(url)
        raise build_http_error(status_code, body) unless status_code.between?(200, 299)
        raise ProviderError, payload["message"].presence || "Twelve Data dividends request failed" if payload_error?(payload)

        payload
      end

      def normalize_dividends(values)
        values.map do |row|
          amount = decimal_value(row["amount"] || row["cash_amount"] || row["value"])
          next if amount.blank?

          {
            ex_date: parsed_time(row["ex_date"] || row["datetime"]).to_date,
            payment_date: parsed_time(row["payment_date"] || row["pay_date"] || row["datetime"]).to_date,
            amount: amount.to_f,
            frequency: row["frequency"]
          }
        end.compact.sort_by { |row| row[:ex_date] }
      end

      def payload_error?(payload)
        payload.is_a?(Hash) && (
          payload["status"].to_s.casecmp("error").zero? ||
          payload["code"].present?
        )
      end
    end
  end
end
