module MarketData
  module Providers
    class TwelveDataProvider < BaseHttpProvider
      API_URL = "https://api.twelvedata.com/quote".freeze
      RATE_LIMIT_SLEEP_SECONDS = 60

      def initialize(api_key: ENV["TWELVEDATA_API_KEY"])
        @api_key = api_key
      end

      def fetch(symbol)
        requested_symbol = symbol.to_s.upcase
        fetch_many([requested_symbol]).fetch(requested_symbol)
      end

      def fetch_many(symbols)
        requested_symbols = normalize_symbols(symbols)
        return {} if requested_symbols.empty?

        Rails.logger.info("TwelveData batch request symbols=#{requested_symbols.join(',')}")
        payload = request_batch_payload_with_retry(requested_symbols)
        results = requested_symbols.index_with do |symbol|
          quote_payload = payload_for_symbol(payload, symbol)
          quote_payload.present? ? normalize_symbol_payload(symbol, quote_payload) : failed_quote(symbol, "missing_from_response")
        end
        log_batch_summary(results)
        results
      rescue ProviderError => e
        Rails.logger.error("TwelveData batch failed symbols=#{requested_symbols.join(',')} error=#{e.message}")
        requested_symbols.index_with { |symbol| failed_quote(symbol, e.message) }
      end

      private

      def request_batch_payload_with_retry(symbols)
        attempts = 0

        begin
          attempts += 1
          request_batch_payload(symbols)
        rescue RateLimitError => e
          if attempts < 2
            Rails.logger.warn(
              "TwelveDataProvider: received 429 for batch of #{symbols.size} symbols, sleeping #{RATE_LIMIT_SLEEP_SECONDS} seconds before retry"
            )
            sleep_for_rate_limit(RATE_LIMIT_SLEEP_SECONDS)
            retry
          end

          raise ProviderError, "Twelve Data rate limit persisted after retry: #{e.message}"
        end
      end

      def request_batch_payload(symbols)
        api_key = require_api_key!(@api_key, "TWELVEDATA_API_KEY")
        url = "#{API_URL}?symbol=#{symbols.join(',')}&apikey=#{api_key}"
        status_code, payload, body = request_json_response(url)
        raise build_http_error(status_code, body) unless status_code.between?(200, 299)
        if rate_limit_payload?(payload)
          raise RateLimitError, payload["message"].presence || "Twelve Data rate limit reached"
        end
        raise ProviderError, payload["message"].presence || "Twelve Data quote request failed" if global_error_payload?(payload)

        payload
      end

      def payload_for_symbol(payload, symbol)
        if payload.is_a?(Hash) && payload["symbol"].present?
          payload["symbol"].to_s.upcase == symbol ? payload : nil
        elsif payload.is_a?(Hash)
          payload[symbol] || payload[symbol.downcase] || payload[symbol.to_sym]
        end
      end

      def normalize_symbol_payload(requested_symbol, payload)
        if payload_error?(payload)
          return failed_quote(requested_symbol, payload["message"].presence || payload["code"].presence || "invalid_symbol")
        end

        price = decimal_value(payload["close"] || payload["price"])
        return failed_quote(requested_symbol, "missing_price") if price.blank?

        {
          symbol: payload["symbol"].presence || requested_symbol,
          price: price,
          day_high: decimal_value(payload["high"]),
          day_low: decimal_value(payload["low"]),
          volume: integer_value(payload["volume"]),
          as_of: parsed_time(payload["datetime"] || payload["timestamp"]),
          provider: "twelvedata",
          fallback_used: false,
          quote_quality: "ok",
          warnings: []
        }
      end

      def failed_quote(symbol, error)
        Rails.logger.warn("TwelveData symbol failure symbol=#{symbol} error=#{error}")

        {
          symbol: symbol,
          price: nil,
          day_high: nil,
          day_low: nil,
          volume: nil,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: true,
          quote_quality: "fallback",
          error: error,
          warnings: ["Twelve Data quote unavailable for #{symbol}"]
        }
      end

      def normalize_symbols(symbols)
        Array(symbols).map { |symbol| symbol.to_s.upcase.strip }.reject(&:blank?).uniq
      end

      def payload_error?(payload)
        payload.is_a?(Hash) && (
          payload["status"].to_s.casecmp("error").zero? ||
          payload["code"].present? ||
          payload["message"].present? && decimal_value(payload["close"] || payload["price"]).blank?
        )
      end

      def global_error_payload?(payload)
        payload.is_a?(Hash) &&
          payload["symbol"].blank? &&
          payload["status"].to_s.casecmp("error").zero? &&
          payload["message"].present?
      end

      def rate_limit_payload?(payload)
        return false unless payload.is_a?(Hash)

        message = payload["message"].to_s.downcase
        payload["code"].to_s == "429" ||
          message.include?("run out of api credits") ||
          message.include?("current limit")
      end

      def sleep_for_rate_limit(seconds)
        sleep(seconds)
      end

      def log_batch_summary(results)
        success_count = results.count { |_symbol, quote| quote[:price].present? && quote[:fallback_used] != true }
        fallback_count = results.count { |_symbol, quote| quote[:fallback_used] == true }
        missing_count = results.count { |_symbol, quote| quote[:price].blank? }
        Rails.logger.info(
          "TwelveData batch success=#{success_count} fallback=#{fallback_count} missing=#{missing_count}"
        )
      end
    end
  end
end
