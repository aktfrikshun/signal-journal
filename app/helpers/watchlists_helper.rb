module WatchlistsHelper
  def watchlist_strategy_mode_options
    Watchlist::STRATEGY_MODES.map { |value| [value.humanize, value] }
  end

  def watchlist_strategy_mode_label(value)
    value.to_s.humanize.presence || "Mixed"
  end

  def watchlist_action_label(analysis)
    case analysis.display_recommendation.to_s
    when "buy_now", "accumulate", "strong_compounder"
      "Buy"
    when "watch", "starter_candidate"
      "Hold"
    else
      "Sell"
    end
  end

  def watchlist_action_badge_class(analysis)
    case watchlist_action_label(analysis)
    when "Buy"
      "dashboard-pill dashboard-pill--solid-success"
    when "Hold"
      "dashboard-pill dashboard-pill--warning"
    else
      "dashboard-pill dashboard-pill--danger"
    end
  end

  def watchlist_member_action_label(row)
    analysis = row[:analysis]
    return "Unscored" if analysis.blank?

    watchlist_action_label(analysis)
  end

  def watchlist_member_action_badge_class(row)
    analysis = row[:analysis]
    return "dashboard-pill dashboard-pill--muted" if analysis.blank?

    watchlist_action_badge_class(analysis)
  end

  def watchlist_member_recommendation_label(row)
    analysis = row[:analysis]
    return "Not analyzed yet" if analysis.blank?

    analysis.display_recommendation.to_s.humanize
  end

  def watchlist_top_member_row(summary)
    summary&.member_rows&.first
  end

  def watchlist_mix_label(summary)
    counts = summary&.summary_counts || {}
    "Buy #{counts.fetch("buy", 0)} · Hold #{counts.fetch("hold", 0)} · Sell #{counts.fetch("sell", 0)}"
  end
end
