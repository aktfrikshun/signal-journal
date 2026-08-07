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
      normalized_symbol = normalize_symbols([symbol]).first
      recommendations = SignalRecommendation.where(symbol: normalized_symbol).order(recommendation_date: :desc, created_at: :desc)
      new(recommendations: recommendations).refresh.merge(requested_symbol_list: [normalized_symbol])
    end

    def self.refresh_symbols(symbols, date: Date.current, stale_only: false)
      normalized_symbols = normalize_symbols(symbols)
      scope = stale_only ? stale_symbol_scope(date: date) : refreshable_scope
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
      refreshable_scope
        .where(
          <<~SQL.squish,
            latest_price_at IS NULL
            OR latest_price_at < :stale_before
            OR EXISTS (
              SELECT 1
              FROM price_snapshots latest_snapshot
              WHERE latest_snapshot.signal_recommendation_id = signal_recommendations.id
                AND latest_snapshot.id = (
                  SELECT ordered_snapshots.id
                  FROM price_snapshots ordered_snapshots
                  WHERE ordered_snapshots.signal_recommendation_id = signal_recommendations.id
                  ORDER BY ordered_snapshots.created_at DESC, ordered_snapshots.id DESC
                  LIMIT 1
                )
                AND (
                  latest_snapshot.fallback_used = TRUE
                  OR latest_snapshot.provider = 'stub'
                  OR latest_snapshot.quote_quality = 'fallback'
                )
            )
          SQL
          stale_before: date.beginning_of_day
        )
    end

    def self.refreshable_scope
      SignalRecommendation.joins(:watchlists).merge(Watchlist.active)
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

      quote_results = MarketData::QuoteResolver.resolve_many(recommendations: @recommendations)
      updated_symbols = 0

      @recommendations.each do |recommendation|
        quote = quote_results.find { |resolved| resolved[:symbol] == recommendation.symbol }
        persisted_quote = quote.merge(signal_recommendation_id: recommendation.id)

        if quote[:latest_price].blank?
          Rails.logger.warn(
            "PriceRefreshService: unresolved #{recommendation.symbol} status=#{quote[:status]} provider=#{quote[:provider]} reason=#{quote[:failure_reason]}"
          )
          next
        end

        persist_quote!(recommendation, quote)
        updated_symbols += 1
        Rails.logger.info("PriceRefreshService: updated #{recommendation.symbol} price=#{quote[:latest_price]} status=#{quote[:status]} provider=#{quote[:provider]}")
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
        quote_resolution_stats: quote_quality_summary.slice(:real_quote_count, :fallback_count, :stale_count, :missing_count, :suspect_count, :provider_counts),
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
        quote_resolution_stats: { real_quote_count: 0, fallback_count: 0, stale_count: 0, missing_count: 0, suspect_count: 0, provider_counts: {} },
        quote_quality_summary: { status: "ok", warnings: [], per_symbol: {} }
      }
    end

    def persist_quote!(recommendation, quote)
      fetched_at = Time.current

      PriceSnapshot.create!(
        signal_recommendation: recommendation,
        symbol: quote[:symbol],
        snapshot_at: quote[:as_of],
        price: quote[:latest_price],
        day_high: quote[:day_high],
        day_low: quote[:day_low],
        volume: quote[:volume],
        provider: quote[:provider],
        fallback_used: quote[:status] != "real",
        quote_quality: quote[:quote_quality]
      )

      recommendation.update!(
        last_price: quote[:latest_price],
        latest_price_at: fetched_at
      )
    end
  end
end
