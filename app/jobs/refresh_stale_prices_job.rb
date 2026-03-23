class RefreshStalePricesJob < ApplicationJob
  queue_as :default
  DEFAULT_BATCH_SIZE = ENV.fetch("REFRESH_STALE_PRICES_BATCH_SIZE", 8).to_i
  DEFAULT_BATCH_SPACING_MINUTES = ENV.fetch("REFRESH_STALE_PRICES_BATCH_SPACING_MINUTES", 1).to_i

  def perform(batch_size: DEFAULT_BATCH_SIZE, spacing_minutes: DEFAULT_BATCH_SPACING_MINUTES, date: Date.current)
    stale_symbols = MarketData::PriceRefreshService.stale_symbols(date: date)
    batches = stale_symbols.each_slice(batch_size).to_a

    Rails.logger.info(
      "RefreshStalePricesJob: enqueueing #{stale_symbols.size} stale symbols in #{batches.size} batches batch_size=#{batch_size} spacing_minutes=#{spacing_minutes}"
    )

    batches.each_with_index do |symbols, index|
      RefreshStalePricesBatchJob.set(wait: index * spacing_minutes.minutes).perform_later(symbols: symbols, date: date)
    end

    result = {
      stale_symbol_count: stale_symbols.size,
      batches_enqueued: batches.size,
      batch_size: batch_size,
      spacing_minutes: spacing_minutes,
      stale_symbols_selected: stale_symbols
    }

    Rails.logger.info(
      "RefreshStalePricesJob: enqueued batches=#{result[:batches_enqueued]} symbols=#{result[:stale_symbol_count]} selected_symbols=#{result[:stale_symbols_selected].join(',')}"
    )
    result
  end
end
