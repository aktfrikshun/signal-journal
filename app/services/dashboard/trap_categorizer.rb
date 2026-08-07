module Dashboard
  class TrapCategorizer
    CATEGORY_ORDER = %w[data_quality late_entry low_upside weak_history weak_edge].freeze

    def self.call(row)
      new(row).call
    end

    def initialize(row)
      @row = row.with_indifferent_access
      @reasons = Array(@row[:bad_reasons]).map(&:to_s)
      @quote_quality = @row[:quote_quality].to_s
      @entry_timing = @row[:entry_timing].to_s
    end

    def call
      {
        category: category,
        label: category.to_s.humanize.tr("_", " "),
        reason: primary_reason
      }
    end

    private

    def category
      return "data_quality" if data_quality?
      return "late_entry" if late_entry?
      return "low_upside" if low_upside?
      return "weak_history" if weak_history?

      "weak_edge"
    end

    def primary_reason
      @reasons.first.presence || fallback_reason
    end

    def fallback_reason
      case category
      when "data_quality"
        "Data quality was not strong enough to trust the setup."
      when "late_entry"
        "The setup looked extended or too close to target."
      when "low_upside"
        "Upside was too limited relative to the risk."
      when "weak_history"
        "Historical edge looked too weak to justify action."
      else
        "The structure looked exciting, but the edge was not strong enough."
      end
    end

    def data_quality?
      @quote_quality.in?(%w[fallback suspect warning]) ||
        @reasons.any? { |reason| reason.match?(/missing|incomplete|fallback|quote|unavailable/i) }
    end

    def late_entry?
      @entry_timing == "late" || @reasons.any? { |reason| reason.match?(/late|extended|near target|too close to the target|chase/i) }
    end

    def low_upside?
      @reasons.any? { |reason| reason.match?(/upside is limited|too close to the target|less room for upside|reward\/risk|low upside/i) }
    end

    def weak_history?
      @reasons.any? { |reason| reason.match?(/historical win rate|weak history|weak edge history|historical edge/i) }
    end
  end
end
