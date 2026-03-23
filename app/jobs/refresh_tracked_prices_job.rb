class RefreshTrackedPricesJob < ApplicationJob
  queue_as :default

  def perform
    tracked_recommendations = SignalRecommendation.tracked.to_a
    Rails.logger.info "RefreshTrackedPricesJob: Processing #{tracked_recommendations.count} tracked recommendations"
    result = MarketData::PriceRefreshService.refresh_recommendations(tracked_recommendations)
    quote_quality_summary = result[:quote_quality_summary]

    Rails.logger.info(
      "RefreshTrackedPricesJob: updated #{result[:updated_symbols]}/#{result[:total_symbols]} symbols, real=#{quote_quality_summary[:real_quote_count]}, fallback=#{quote_quality_summary[:fallback_count]}, providers=#{quote_quality_summary[:provider_counts]}"
    )
    Rails.logger.warn(
      "RefreshTrackedPricesJob: refreshed #{result[:total_symbols]} symbols, #{quote_quality_summary[:fallback_count]} fallback, repeated price warning for #{quote_quality_summary[:repeated_price_groups].keys.join(', ')}"
    ) if quote_quality_summary[:status] != "ok"
    Rails.logger.info "RefreshTrackedPricesJob: Completed"

    result
  end
end
