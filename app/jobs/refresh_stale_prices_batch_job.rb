class RefreshStalePricesBatchJob < ApplicationJob
  queue_as :default

  def perform(symbols:, date: Date.current)
    normalized_symbols = MarketData::PriceRefreshService.normalize_symbols(symbols)
    Rails.logger.info("RefreshStalePricesBatchJob: processing symbols=#{normalized_symbols.join(',')}")

    result = MarketData::PriceRefreshService.refresh_symbols(
      normalized_symbols,
      date: date,
      stale_only: true
    )
    quote_quality_summary = result[:quote_quality_summary]

    Rails.logger.info(
      "RefreshStalePricesBatchJob: updated=#{result[:updated_symbols]}/#{result[:total_symbols]} symbols=#{normalized_symbols.join(',')} real=#{quote_quality_summary[:real_quote_count]} fallback=#{quote_quality_summary[:fallback_count]}"
    )

    result
  end
end
