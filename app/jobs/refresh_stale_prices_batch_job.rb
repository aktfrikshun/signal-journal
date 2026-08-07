class RefreshStalePricesBatchJob < ApplicationJob
  queue_as :default
  MAX_RATE_LIMIT_RETRIES = 3
  RATE_LIMIT_RETRY_WAIT = 2.minutes

  def perform(symbols:, date: Date.current, rate_limit_retry_attempt: 0)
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

    reenqueue_rate_limited_symbols(
      result[:quote_results],
      date: date,
      rate_limit_retry_attempt: rate_limit_retry_attempt
    )

    result
  end

  private

  def reenqueue_rate_limited_symbols(quote_results, date:, rate_limit_retry_attempt:)
    symbols = Array(quote_results).filter_map do |quote|
      quote[:symbol] if rate_limited_error?(quote[:error] || quote[:failure_reason])
    end.uniq
    return if symbols.empty?

    next_attempt = rate_limit_retry_attempt + 1
    if next_attempt > MAX_RATE_LIMIT_RETRIES
      Rails.logger.warn(
        "RefreshStalePricesBatchJob: exhausted rate limit retries symbols=#{symbols.join(',')} attempts=#{rate_limit_retry_attempt}"
      )
      return
    end

    self.class.set(wait: RATE_LIMIT_RETRY_WAIT).perform_later(
      symbols: symbols,
      date: date,
      rate_limit_retry_attempt: next_attempt
    )

    Rails.logger.warn(
      "RefreshStalePricesBatchJob: re-enqueued rate-limited symbols=#{symbols.join(',')} attempt=#{next_attempt} wait_seconds=#{RATE_LIMIT_RETRY_WAIT.to_i}"
    )
  end

  def rate_limited_error?(error)
    message = error.to_s.downcase
    message.include?("rate limit") ||
      message.include?("api credits") ||
      message.include?("current limit") ||
      message.include?("http 429")
  end
end
