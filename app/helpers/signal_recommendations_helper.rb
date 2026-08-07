module SignalRecommendationsHelper
  def signal_recommendation_supports_extended_fields?(record)
    signal_attribute_available?(record, :strategy_type)
  end

  def signal_attribute_available?(record, attribute)
    record.respond_to?(:has_attribute?) && record.has_attribute?(attribute)
  end

  def signal_attribute_value(record, attribute, default = nil)
    return default unless signal_attribute_available?(record, attribute)

    value = record.public_send(attribute)
    value.presence || default
  end

  def signal_strategy_type_options
    SignalRecommendation::STRATEGY_TYPES.map { |value| [value.humanize, value] }
  end

  def signal_strategy_group_options
    SignalRecommendation::STRATEGY_GROUPS.keys.map { |value| [value.humanize, value] }
  end

  def signal_theme_options
    SignalRecommendation::THEMES.map { |value| [value.humanize, value] }
  end

  def signal_sub_theme_options
    SignalRecommendation::SUB_THEMES.map { |value| [value.humanize, value] }
  end

  def signal_source_options
    SignalRecommendation::SOURCES
  end

  def strategy_type_label(value)
    value.to_s.humanize.presence || "General"
  end

  def strategy_group_label(value)
    value.to_s.humanize.presence || "Other"
  end

  def theme_label(value)
    normalized = value.to_s
    return "No theme assigned" if normalized.blank?
    return "Unclassified" if normalized.in?(%w[general unknown n/a])

    normalized.humanize
  end

  def source_label(value)
    value.presence || "Unknown"
  end
end
