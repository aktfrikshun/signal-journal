module ReviewHelper
  MISSED_WINNER_SECTION_TITLES = {
    "high_quality_miss" => "High-Quality Misses",
    "early_move" => "Early Moves",
    "noise" => "Noise"
  }.freeze

  MISSED_WINNER_SECTION_DESCRIPTIONS = {
    "high_quality_miss" => "Strong candidates we passed on that later proved out.",
    "early_move" => "Names that moved before the system had full confirmation.",
    "noise" => "Later winners that still did not look strong enough to justify action at the time."
  }.freeze

  def missed_winner_section_title(classification)
    MISSED_WINNER_SECTION_TITLES.fetch(classification.to_s, classification.to_s.humanize)
  end

  def missed_winner_section_description(classification)
    MISSED_WINNER_SECTION_DESCRIPTIONS.fetch(classification.to_s, "")
  end

  def missed_winner_confidence_color(confidence)
    case confidence.to_s
    when "high"
      "#2e7d32"
    when "medium"
      "#f57c00"
    else
      "#6b7280"
    end
  end

  def tuning_confidence_color(confidence)
    missed_winner_confidence_color(confidence)
  end

  def tuning_suggestion_border_color(suggestion)
    suggestion[:keep_current] ? "#2e7d32" : "#1976d2"
  end

  def tuning_section_title(keep_current)
    keep_current ? "Keep / Reinforce Current Behavior" : "Suggested Changes"
  end
end
