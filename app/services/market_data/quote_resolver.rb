module MarketData
  class QuoteResolver
    # Root-cause note:
    # The earlier pipeline let unresolved provider responses collapse into ambiguous
    # nil or "warning" states, and the brief only counted `ok`/`fallback`. That made
    # compounder runs look empty even when structure/fundamental data was still usable.
    # This resolver makes quote status explicit so downstream analysis can separate
    # "price timing unavailable" from "bad candidate".
    SUPPORTED_STATUSES = %w[real fallback stale missing suspect].freeze

    def self.resolve_many(recommendations:, fetcher: MarketData::QuoteFetcher)
      new(recommendations:, fetcher: fetcher).resolve_many
    end

    def initialize(recommendations:, fetcher:)
      @recommendations = Array(recommendations).compact
      @fetcher = fetcher
    end

    def resolve_many
      raw_quotes = @fetcher.fetch_many(@recommendations.map(&:symbol).uniq)

      @recommendations.map do |recommendation|
        raw_quote = raw_quotes[recommendation.symbol.to_s.upcase]
        resolve_quote(recommendation, raw_quote)
      end
    end

    private

    def resolve_quote(recommendation, raw_quote)
      return resolve_missing_with_fallback(recommendation, raw_quote, reason: "missing_quote_payload") if raw_quote.blank?

      if raw_quote[:price].present?
        return normalize_real_or_suspect(recommendation, raw_quote) unless raw_quote[:fallback_used]

        return {
          symbol: recommendation.symbol,
          latest_price: raw_quote[:price].to_d,
          day_high: raw_quote[:day_high],
          day_low: raw_quote[:day_low],
          volume: raw_quote[:volume],
          as_of: raw_quote[:as_of] || Time.current,
          source: raw_quote[:provider].presence || "resolved_fallback",
          provider: raw_quote[:provider].presence || "resolved_fallback",
          status: "fallback",
          quote_quality: "fallback",
          fallback_used: true,
          failure_reason: raw_quote[:error],
          warnings: Array(raw_quote[:warnings])
        }
      end

      resolve_missing_with_fallback(recommendation, raw_quote, reason: raw_quote[:error].presence || "missing_price")
    end

    def normalize_real_or_suspect(recommendation, raw_quote)
      status = raw_quote[:quote_quality].to_s == "suspect" ? "suspect" : "real"
      {
        symbol: recommendation.symbol,
        latest_price: raw_quote[:price].to_d,
        day_high: raw_quote[:day_high],
        day_low: raw_quote[:day_low],
        volume: raw_quote[:volume],
        as_of: raw_quote[:as_of] || Time.current,
        source: raw_quote[:provider].presence || "unknown",
        provider: raw_quote[:provider].presence || "unknown",
        status: status,
        quote_quality: status == "real" ? "ok" : "suspect",
        fallback_used: false,
        failure_reason: raw_quote[:error],
        warnings: Array(raw_quote[:warnings])
      }
    end

    def resolve_missing_with_fallback(recommendation, raw_quote, reason:)
      snapshot = recommendation.price_snapshots.order(created_at: :desc).first

      if snapshot&.price.present?
        snapshot_stale = stale_timestamp?(snapshot.created_at)
        return {
          symbol: recommendation.symbol,
          latest_price: snapshot.price.to_d,
          as_of: snapshot.snapshot_at || snapshot.created_at,
          source: "stored_snapshot",
          provider: snapshot.provider.presence || "stored_snapshot",
          status: snapshot_stale ? "stale" : "fallback",
          quote_quality: snapshot_stale ? "stale" : "fallback",
          fallback_used: true,
          failure_reason: reason,
          warnings: Array(raw_quote&.dig(:warnings)) + ["Using the latest stored snapshot because live quote resolution failed"]
        }
      end

      if recommendation.last_price.present?
        last_price_stale = stale_timestamp?(recommendation.latest_price_at)
        return {
          symbol: recommendation.symbol,
          latest_price: recommendation.last_price.to_d,
          as_of: recommendation.latest_price_at,
          source: "stored_last_price",
          provider: "stored_last_price",
          status: last_price_stale ? "stale" : "fallback",
          quote_quality: last_price_stale ? "stale" : "fallback",
          fallback_used: true,
          failure_reason: reason,
          warnings: Array(raw_quote&.dig(:warnings)) + ["Using the last persisted price because live quote resolution failed"]
        }
      end

      {
        symbol: recommendation.symbol,
        latest_price: nil,
        as_of: recommendation.latest_price_at,
        source: raw_quote&.dig(:provider).presence || "unresolved",
        provider: raw_quote&.dig(:provider).presence || "unresolved",
        status: "missing",
        quote_quality: "missing",
        fallback_used: false,
        failure_reason: reason,
        warnings: Array(raw_quote&.dig(:warnings)) + ["No live or stored price was available"]
      }
    end

    def stale_timestamp?(value)
      return true if value.blank?

      value.to_time < 1.day.ago
    rescue StandardError
      true
    end
  end
end
