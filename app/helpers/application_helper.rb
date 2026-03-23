module ApplicationHelper
  def price_last_updated_label(record)
    timestamp = record.respond_to?(:latest_price_at) ? record.latest_price_at : nil
    price_last_updated_timestamp_label(timestamp)
  end

  def price_last_updated_timestamp_label(timestamp)
    return "Not fetched yet" if timestamp.blank?

    "#{time_ago_in_words(timestamp)} ago (#{timestamp.in_time_zone.strftime('%b %-d, %Y %-I:%M %p')})"
  end
end
