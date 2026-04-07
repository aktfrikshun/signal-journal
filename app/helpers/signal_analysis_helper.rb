module SignalAnalysisHelper
  def analysis_sections(analyses)
    {
      "Best Candidates for Action" => analyses.select(&:buy_now_recommendation?),
      "Worth Watching" => analyses.select(&:watch_recommendation?),
      "Pass for Now" => analyses.select(&:skip_recommendation?)
    }
  end

  def strategy_analysis_sections(analyses)
    analyses.group_by { |analysis| analysis.strategy_type.presence || analysis.signal_recommendation.strategy_type }.sort.to_h
  end

  def analysis_section_accent(title)
    case title
    when "Best Candidates for Action"
      "#2e7d32"
    when "Worth Watching"
      "#1976d2"
    else
      "#6b7280"
    end
  end

  def confidence_color(confidence)
    case confidence.to_s
    when "high"
      "#2e7d32"
    when "medium"
      "#f57c00"
    when "low"
      "#d32f2f"
    else
      "#999999"
    end
  end

  def analysis_badges(analysis)
    badges = []
    badges << strategy_type_label(analysis.strategy_type || analysis.signal_recommendation.strategy_type)
    badges << theme_label(analysis.theme || analysis.signal_recommendation.theme)
    badges << "Starter Candidate" if analysis.starter_candidate?
    badges << "Open trade exists" if analysis.has_open_trade?
    badges << "Data incomplete" if analysis.data_incomplete?
    badges << "Buy Now eligible" if analysis.buy_now_eligible?
    badges << "Needs updated price" if analysis.signal_recommendation.latest_price_at.blank? || analysis.signal_recommendation.latest_price_at.to_date < Date.current
    badges << "Quote suspect" if analysis.metadata_json["quote_quality"] == "suspect"
    badges << "Fallback quote" if analysis.metadata_json["quote_fallback_used"] == true
    badges.concat(Array(analysis.metadata_json["momentum_flags"]))
    badges.concat(Array(analysis.metadata_json["breakout_flags"]))
    badges.concat(Array(analysis.metadata_json["trend_flags"]))
    badges << "#{analysis.metadata_json['quote_provider']} quote" if analysis.metadata_json["quote_provider"].present?
    badges.uniq
  end

  def analysis_display_recommendation(analysis)
    analysis.display_recommendation.to_s.humanize
  end

  def analysis_badge_style(badge)
    case badge
    when "Starter Candidate"
      "padding:4px 8px; border-radius:999px; background:#ffecb3; color:#7a5200; font-size:12px;"
    else
      "padding:4px 8px; border-radius:999px; background:#eceff1; font-size:12px;"
    end
  end
end
