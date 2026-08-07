module DashboardHelper
  def dashboard_icon(name)
    paths = {
      "opportunity" => '<path d="M12 3 14.9 8.8 21 9.7l-4.5 4.3 1.1 6-5.6-2.9-5.6 2.9 1.1-6L3 9.7l6.1-.9L12 3Z"/>',
      "warning" => '<path d="M12 3 2.5 20h19L12 3Zm0 5.3 4.7 8.2H7.3L12 8.3Zm-1 2.2v3.9h2v-3.9h-2Zm0 5.1v1.7h2v-1.7h-2Z"/>',
      "starter" => '<path d="M12 4a8 8 0 1 0 8 8h-3l4.5 4.5L26 12h-3a11 11 0 1 1-3.2-7.8L17.7 6A8 8 0 0 0 12 4Z" transform="scale(.5) translate(-2 -2)"/>',
      "compounder" => '<path d="M4 18h16v2H2V4h2v14Zm3-2-2-2 4.5-4.5 3 3L20 5l1.5 1.5-9 9-3-3L7 16Z"/>',
      "theme" => '<path d="M12 2 4 6v6c0 5.5 3.8 10.7 8 12 4.2-1.3 8-6.5 8-12V6l-8-4Zm0 2.2 6 3v4.8c0 4.4-2.9 8.7-6 9.9-3.1-1.2-6-5.5-6-9.9V7.2l6-3Zm-1 4.8h2v7h-2V9Zm0 8.5h2v2h-2v-2Z"/>',
      "timing" => '<path d="M12 2a10 10 0 1 0 10 10A10 10 0 0 0 12 2Zm0 2a8 8 0 1 1-8 8 8 8 0 0 1 8-8Zm-1 3h2v5.2l3.6 2.2-1 1.7L11 13.2V7Z"/>',
      "signal" => '<path d="M3 17h3.5l2.2-7 3.1 10 2.9-6H21v2h-4.9L11.6 25l-3-9.6L7.9 19H3v-2Z" transform="scale(.8) translate(1 -5)"/>',
      "summary" => '<path d="M4 5h16v2H4V5Zm0 6h16v2H4v-2Zm0 6h10v2H4v-2Z"/>',
      "filter" => '<path d="M3 5h18l-7 8v5l-4 2v-7L3 5Z"/>',
      "refresh" => '<path d="M12 5V2l4 4-4 4V7a5 5 0 1 0 4.9 6h2.1A7 7 0 1 1 12 5Z"/>',
      "alert" => '<path d="M12 3a4 4 0 0 0-4 4v1.1c0 .7-.2 1.4-.6 2L6 12.5V14h12v-1.5l-1.4-2.4c-.4-.6-.6-1.3-.6-2V7a4 4 0 0 0-4-4Zm0 19a2.5 2.5 0 0 0 2.4-2h-4.8A2.5 2.5 0 0 0 12 22Z"/>'
    }

    path = paths.fetch(name.to_s, paths["summary"])
    tag.span(
      tag.svg(path.html_safe, viewBox: "0 0 24 24", fill: "currentColor", aria: { hidden: true }),
      class: "dashboard-icon dashboard-icon--#{name}"
    )
  end

  def dashboard_theme_label(value, kind: :theme)
    normalized = value.to_s

    if normalized.blank?
      return kind == :sub_theme ? "No sub-theme assigned" : "No theme assigned"
    end

    case normalized
    when "general"
      "Unclassified"
    when "unknown"
      "Unclassified"
    else
      normalized.humanize
    end
  end

  def dashboard_timing_label(record_or_value)
    if record_or_value.respond_to?(:entry_timing)
      return record_or_value.entry_timing.to_s.humanize if record_or_value.entry_timing.present?
      return "Early" if record_or_value.respond_to?(:starter_candidate?) && record_or_value.starter_candidate?
      return "Optimal" if record_or_value.respond_to?(:buy_now_eligible?) && record_or_value.buy_now_eligible?
      metadata = record_or_value.respond_to?(:metadata_json) ? record_or_value.metadata_json : {}
      return "Timing Unknown" if metadata["provisional"] == true || metadata["quote_status"].in?(%w[stale missing fallback])

      return "Late" if metadata["near_target"] == true
      return "Unclassified"
    end

    value = record_or_value.to_s
    return "Timing Unknown" if value.blank?

    value.humanize
  end

  def dashboard_badge_class(kind, value = nil)
    classes = ["dashboard-pill"]

    case kind.to_s
    when "timing"
      classes << case value.to_s
                 when "optimal" then "dashboard-pill--success"
                 when "early" then "dashboard-pill--warning"
                 else "dashboard-pill--danger"
                 end
    when "recommendation"
      classes << case value.to_s
                 when "buy_now", "strong_compounder" then "dashboard-pill--solid-success"
                 when "starter_candidate", "accumulate", "watch" then "dashboard-pill--outline"
                 else "dashboard-pill--muted"
                 end
    when "trap"
      classes << "dashboard-pill--#{value.to_s.dasherize}"
    when "alert"
      classes << case value.to_s
                 when "high" then "dashboard-pill--danger"
                 when "medium" then "dashboard-pill--warning"
                 else "dashboard-pill--info"
                 end
    when "theme"
      classes << "dashboard-pill--slate"
    else
      classes << "dashboard-pill--slate"
    end

    classes.join(" ")
  end

  def dashboard_tier_label(value)
    case value.to_s
    when "elite"
      "Elite"
    when "strong"
      "Strong"
    when "watchlist"
      "Watchlist"
    when "discard"
      "Discard"
    else
      "Unranked"
    end
  end

  def dashboard_tier_class(value)
    classes = ["dashboard-pill"]
    classes << case value.to_s
               when "elite" then "dashboard-pill--success"
               when "strong" then "dashboard-pill--info"
               when "watchlist" then "dashboard-pill--warning"
               else "dashboard-pill--muted"
               end
    classes.join(" ")
  end

  def dashboard_tier_style(value)
    case value.to_s
    when "elite"
      "padding:4px 8px; border-radius:999px; background:#dcedc8; color:#2e7d32; font-size:12px;"
    when "strong"
      "padding:4px 8px; border-radius:999px; background:#e3f2fd; color:#1565c0; font-size:12px;"
    when "watchlist"
      "padding:4px 8px; border-radius:999px; background:#fff8e1; color:#8d6e00; font-size:12px;"
    else
      "padding:4px 8px; border-radius:999px; background:#f5f5f5; color:#616161; font-size:12px;"
    end
  end

  def dashboard_badge_style(kind, value = nil)
    case kind.to_s
    when "timing"
      case value.to_s
      when "optimal"
        "padding:4px 8px; border-radius:999px; background:#dcedc8; color:#2e7d32; font-size:12px;"
      when "early"
        "padding:4px 8px; border-radius:999px; background:#fff8e1; color:#8d6e00; font-size:12px;"
      else
        "padding:4px 8px; border-radius:999px; background:#ffebee; color:#c62828; font-size:12px;"
      end
    when "recommendation"
      case value.to_s
      when "buy_now", "strong_compounder"
        "padding:4px 8px; border-radius:999px; background:#2e7d32; color:white; font-size:12px;"
      when "starter_candidate", "accumulate", "watch"
        "padding:4px 8px; border-radius:999px; background:#fff; color:#1976d2; border:1px solid #1976d2; font-size:12px;"
      else
        "padding:4px 8px; border-radius:999px; background:#f5f5f5; color:#616161; font-size:12px;"
      end
    else
      "padding:4px 8px; border-radius:999px; background:#eceff1; color:#455a64; font-size:12px;"
    end
  end

  def dashboard_trap_label(category)
    category.to_s.humanize
  end

  def dashboard_alert_label(alert)
    alert.alert_type.to_s.humanize
  end

  def dashboard_alert_subject(alert)
    alert.subject_label
  end

  def dashboard_notification_subject(notification)
    notification.symbol.presence || notification.title
  end

  def dashboard_notification_badge_class(notification)
    dashboard_badge_class("alert", notification.severity)
  end

  def dashboard_trap_style(category)
    case category.to_s
    when "data_quality"
      "padding:4px 8px; border-radius:999px; background:#fff3e0; color:#8d6e00; font-size:12px;"
    when "late_entry"
      "padding:4px 8px; border-radius:999px; background:#ffebee; color:#c62828; font-size:12px;"
    when "low_upside"
      "padding:4px 8px; border-radius:999px; background:#f3e5f5; color:#6a1b9a; font-size:12px;"
    when "weak_history"
      "padding:4px 8px; border-radius:999px; background:#ede7f6; color:#4527a0; font-size:12px;"
    else
      "padding:4px 8px; border-radius:999px; background:#eceff1; color:#455a64; font-size:12px;"
    end
  end

  def pricing_refresh_state(last_price_refresh_at, stale_symbols_remaining:, queue_stats:)
    return "Queued" if queue_stats.present? && (queue_stats[:queued].positive? || queue_stats[:scheduled].positive?)
    return "Up to date" if stale_symbols_remaining.to_i.zero? && last_price_refresh_at.present?
    return "Needs refresh" if stale_symbols_remaining.to_i.positive?

    "Not started"
  end

  def intraday_monitor_state(payload)
    return "Disabled" unless payload[:enabled]
    return "Live Monitoring Active" if payload[:live]
    return "Market Closed" if payload[:last_status] == "closed_market"

    "Standby"
  end

  def intraday_monitor_color(payload)
    return "#6b7280" unless payload[:enabled]
    return "#2e7d32" if payload[:live]
    return "#455a64" if payload[:last_status] == "closed_market"

    "#f57c00"
  end

  def heartbeat_state_label(payload)
    return "Healthy" if payload[:healthy]
    return payload[:status].to_s.humanize if payload[:status].present?

    "Unknown"
  end

  def heartbeat_state_color(payload)
    return "#2e7d32" if payload[:healthy]
    return "#c62828" if payload[:status] == "failed"
    return "#455a64" if payload[:status] == "closed_market"

    "#f57c00"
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

  def dashboard_trap_class(category)
    "#{dashboard_badge_class('trap', category)} dashboard-pill--compact"
  end

  def dashboard_bar_width(value, max_value)
    return 0 if max_value.to_f <= 0

    ((value.to_f / max_value.to_f) * 100).round(1)
  end

  def dashboard_count_label(count, singular, plural = nil)
    word = count.to_i == 1 ? singular : (plural || "#{singular}s")
    "#{count} #{word}"
  end
end
