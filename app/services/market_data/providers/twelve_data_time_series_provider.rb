module MarketData
  module Providers
    class TwelveDataTimeSeriesProvider < BaseHttpProvider
      API_URL = "https://api.twelvedata.com/time_series".freeze
      RATE_LIMIT_SLEEP_SECONDS = 60

      def initialize(api_key: ENV["TWELVEDATA_API_KEY"])
        @api_key = api_key
      end

      def fetch(symbol, outputsize: 30)
        requested_symbol = symbol.to_s.upcase
        payload = request_payload_with_retry(requested_symbol, outputsize: outputsize)
        values = Array(payload["values"])

        {
          symbol: requested_symbol,
          provider: "twelvedata",
          candles: normalize_candles(values),
          unavailable_reason: nil
        }
      rescue ProviderError => e
        Rails.logger.warn("TwelveDataTimeSeriesProvider: symbol=#{requested_symbol} error=#{e.message}")
        {
          symbol: requested_symbol,
          provider: "twelvedata",
          candles: [],
          unavailable_reason: e.message
        }
      end

      private

      def request_payload_with_retry(symbol, outputsize:)
        attempts = 0

        begin
          attempts += 1
          request_payload(symbol, outputsize: outputsize)
        rescue RateLimitError => e
          if attempts < 2
            Rails.logger.warn(
              "TwelveDataTimeSeriesProvider: received 429 for #{symbol}, sleeping #{RATE_LIMIT_SLEEP_SECONDS} seconds before retry"
            )
            sleep(RATE_LIMIT_SLEEP_SECONDS)
            retry
          end

          raise ProviderError, "Twelve Data time series rate limit persisted after retry: #{e.message}"
        end
      end

      def request_payload(symbol, outputsize:)
        api_key = require_api_key!(@api_key, "TWELVEDATA_API_KEY")
        url = "#{API_URL}?symbol=#{symbol}&interval=1day&outputsize=#{outputsize}&apikey=#{api_key}"
        status_code, payload, body = request_json_response(url)
        raise build_http_error(status_code, body) unless status_code.between?(200, 299)
        raise RateLimitError, payload["message"].presence || "Twelve Data rate limit reached" if rate_limit_payload?(payload)
        raise ProviderError, payload["message"].presence || "Twelve Data time series request failed" if payload_error?(payload)

        payload
      end

      def normalize_candles(values)
        values.reverse.map do |row|
          {
            timestamp: parsed_time(row["datetime"]),
            close: decimal_value(row["close"])&.to_f,
            high: decimal_value(row["high"])&.to_f,
            low: decimal_value(row["low"])&.to_f,
            open: decimal_value(row["open"])&.to_f,
            volume: integer_value(row["volume"])
          }
        end.select { |row| row[:close].present? }
      end

      def payload_error?(payload)
        payload.is_a?(Hash) &&
          (payload["status"].to_s.casecmp("error").zero? ||
          payload["code"].present? ||
          payload["values"].blank?)
      end

      def rate_limit_payload?(payload)
        return false unless payload.is_a?(Hash)

        message = payload["message"].to_s.downcase
        payload["code"].to_s == "429" ||
          message.include?("run out of api credits") ||
          message.include?("current limit")
      end
    end
  end
end
