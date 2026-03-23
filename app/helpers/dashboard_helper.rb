module DashboardHelper
  def pricing_refresh_state(last_price_refresh_at, stale_symbols_remaining:, queue_stats:)
    return "Queued" if queue_stats.present? && (queue_stats[:queued].positive? || queue_stats[:scheduled].positive?)
    return "Up to date" if stale_symbols_remaining.to_i.zero? && last_price_refresh_at.present?
    return "Needs refresh" if stale_symbols_remaining.to_i.positive?

    "Not started"
  end

  def pricing_refresh_color(last_price_refresh_at, stale_symbols_remaining:, queue_stats:)
    case pricing_refresh_state(last_price_refresh_at, stale_symbols_remaining:, queue_stats:)
    when "Up to date"
      "#2e7d32"
    when "Queued"
      "#1976d2"
    when "Needs refresh"
      "#f57c00"
    else
      "#6b7280"
    end
  end
end
