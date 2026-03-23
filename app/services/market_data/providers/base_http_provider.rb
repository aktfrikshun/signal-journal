require "json"
require "net/http"
require "uri"

module MarketData
  module Providers
    class BaseHttpProvider
      class ProviderError < StandardError; end
      class RateLimitError < ProviderError; end

      private

      def request_json(url)
        status_code, payload, body = request_json_response(url)
        unless status_code.between?(200, 299)
          raise build_http_error(status_code, body)
        end

        payload
      end

      def require_api_key!(value, name)
        return value if value.present?

        raise ProviderError, "#{name} is not configured"
      end

      def parsed_time(value)
        return Time.current if value.blank?

        Time.zone.parse(value.to_s) || Time.current
      rescue ArgumentError, TypeError
        Time.current
      end

      def parsed_unix_time(value)
        return Time.current if value.blank?

        Time.zone.at(value.to_i)
      rescue ArgumentError, TypeError
        Time.current
      end

      def decimal_value(value)
        return if value.blank?

        BigDecimal(value.to_s)
      rescue ArgumentError
        nil
      end

      def integer_value(value)
        return if value.blank?

        value.to_i
      rescue ArgumentError
        nil
      end

      def request_json_response(url)
        uri = URI.parse(url)
        response = Net::HTTP.get_response(uri)
        [response.code.to_i, parse_response_body(response.body), response.body.to_s]
      end

      def parse_response_body(body)
        return {} if body.blank?

        JSON.parse(body)
      rescue JSON::ParserError => e
        raise ProviderError, "Invalid JSON response: #{e.message}"
      end

      def build_http_error(status_code, body)
        message = "HTTP #{status_code}: #{body.to_s.tr("\n", " ").truncate(200)}"
        return RateLimitError.new(message) if status_code == 429

        ProviderError.new(message)
      end
    end
  end
end
