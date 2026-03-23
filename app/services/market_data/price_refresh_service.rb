module MarketData
  class PriceRefreshService
    DEFAULT_STALE_LIMIT = 8
    PRIORITY_SQL = <<~SQL.squish.freeze
      CASE signal_recommendations.status
      WHEN 'new' THEN 0
      WHEN 'watching' THEN 1
      WHEN 'acted_on' THEN 2
      ELSE 3
      END
    SQL

    def self.refresh_recommendations(recommendations)
      new(recommendations: recommendations).refresh
    end

    def self.refresh_symbol(symbol)
      refresh_symbols([symbol])
    end

    def self.refresh_symbols(symbols, date: Date.current, stale_only: false)
      normalized_symbols = normalize_symbols(symbols)
      scope = stale_only ? stale_symbol_scope(date: date) : SignalRecommendation.all
      recommendations = scope.where(symbol: normalized_symbols).order(recommendation_date: :desc, created_at: :desc)
      new(recommendations: recommendations).refresh.merge(requested_symbol_list: normalized_symbols)
    end

    def self.refresh_stale(limit: DEFAULT_STALE_LIMIT, date: Date.current)
      selected_symbols = stale_symbols(limit: limit, date: date)
      refresh_symbols(selected_symbols, date: date, stale_only: true).merge(
        stale_limit: limit,
        stale_symbols_selected: selected_symbols,
        remaining_stale_symbol_count: stale_symbol_scope(date: date).distinct.count(:symbol)
      )
    end

    def self.stale_recommendations(limit:, date:)
      selected_symbols = stale_symbols(limit: limit, date: date)
      stale_symbol_scope(date: date)
        .where(symbol: selected_symbols)
        .order(Arel.sql(PRIORITY_SQL), recommendation_date: :desc, created_at: :desc)
        .to_a
    end

    def self.stale_symbols(limit: nil, date: Date.current)
      ordered = stale_symbol_scope(date: date)
        .order(Arel.sql(PRIORITY_SQL), recommendation_date: :desc, created_at: :desc)
        .pluck(:symbol)
        .uniq

      limit.present? ? ordered.first(limit) : ordered
    end

    def self.stale_symbol_scope(date:)
      SignalRecommendation
        .tracked
        .where("latest_price_at IS NULL OR latest_price_at < ?", date.beginning_of_day)
    end

    def self.normalize_symbols(symbols)
      Array(symbols).filter_map do |symbol|
        normalized = symbol.to_s.upcase.strip
        normalized if normalized.present?
      end.uniq
    end

    def initialize(recommendations:)
      @recommendations = Array(recommendations).compact.uniq(&:id)
    end

    def refresh
      return empty_result if @recommendations.empty?

      quote_results = []
      updated_symbols = 0
      quote_map = MarketData::QuoteFetcher.fetch_many(@recommendations.map(&:symbol).uniq)

      @recommendations.each do |recommendation|
        quote = quote_for(recommendation, quote_map)
        quote_results << quote.merge(signal_recommendation_id: recommendation.id)

        if quote[:price].blank?
          Rails.logger.warn(
            "PriceRefreshService: skipped #{recommendation.symbol} provider=#{quote[:provider]} error=#{quote[:error]}"
          )
          next
        end

        persist_quote!(recommendation, quote)
        updated_symbols += 1
        Rails.logger.info("PriceRefreshService: updated #{recommendation.symbol} price=#{quote[:price]} provider=#{quote[:provider]}")
      rescue StandardError => e
        Rails.logger.error("PriceRefreshService: failed #{recommendation.symbol} error=#{e.message}")
      end

      quote_quality_summary = MarketData::QuoteQualityChecker.check(
        recommendations: @recommendations,
        quote_results: quote_results
      )

      {
        total_symbols: @recommendations.size,
        requested_symbols: @recommendations.map(&:symbol).uniq.size,
        updated_symbols: updated_symbols,
        quote_results: quote_results,
        quote_quality_summary: quote_quality_summary
      }
    end

    private

    def empty_result
      {
        total_symbols: 0,
        requested_symbols: 0,
        updated_symbols: 0,
        quote_results: [],
        quote_quality_summary: { status: "ok", warnings: [], per_symbol: {} }
      }
    end

    def quote_for(recommendation, quote_map)
      quote_map.fetch(recommendation.symbol) do
        {
          symbol: recommendation.symbol,
          price: nil,
          provider: ENV["MARKET_DATA_PROVIDER"].presence || "stub",
          fallback_used: true,
          quote_quality: "fallback",
          error: "missing_batch_result",
          warnings: ["No quote returned for #{recommendation.symbol}"]
        }
      end
    end

    def persist_quote!(recommendation, quote)
      fetched_at = Time.current

      PriceSnapshot.create!(
        signal_recommendation: recommendation,
        symbol: quote[:symbol],
        snapshot_at: quote[:as_of],
        price: quote[:price],
        day_high: quote[:day_high],
        day_low: quote[:day_low],
        volume: quote[:volume],
        provider: quote[:provider],
        fallback_used: quote[:fallback_used] || false,
        quote_quality: quote[:quote_quality]
      )

      recommendation.update!(
        last_price: quote[:price],
        latest_price_at: fetched_at
      )
    end
  end
end
