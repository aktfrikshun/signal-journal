module Dashboard
  class RunSummaryPresenter
    def initialize(top_opportunities:, starter_candidates:, tactical_trade_setups:, compounder_leaders:, categorized_traps:, excluded_incomplete_count:)
      @top_opportunities = Array(top_opportunities)
      @starter_candidates = Array(starter_candidates)
      @tactical_trade_setups = tactical_trade_setups || {}
      @compounder_leaders = compounder_leaders || {}
      @categorized_traps = Array(categorized_traps)
      @excluded_incomplete_count = excluded_incomplete_count.to_i
    end

    def summary_line
      parts = []
      parts << headline
      parts << starter_line if @starter_candidates.any?
      parts << trap_line if @categorized_traps.any?
      parts << downgrade_line if @excluded_incomplete_count.positive?
      parts.compact.join(" ")
    end

    def watchful_mode?
      elite_count.zero? && strong_count.zero?
    end

    def elite_count
      @top_opportunities.count { |row| row[:tier].to_s == "elite" }
    end

    def strong_count
      @top_opportunities.count { |row| row[:tier].to_s == "strong" }
    end

    private

    def headline
      breakout_count = Array(@tactical_trade_setups[:confirmed_breakouts]).size
      compounder_count = @compounder_leaders.values.flatten.uniq(&:id).size

      if breakout_count.zero? && compounder_count.zero?
        "No confirmed breakouts or compounder leaders surfaced in this run."
      elsif breakout_count.positive? && compounder_count.zero?
        "#{breakout_count} tactical breakout#{'s' unless breakout_count == 1} surfaced, but compounders stayed quiet."
      elsif breakout_count.zero? && compounder_count.positive?
        "Compounders led this run with #{compounder_count} credible leader#{'s' unless compounder_count == 1}, while tactical breakouts stayed quiet."
      else
        "#{breakout_count} tactical breakout#{'s' unless breakout_count == 1} and #{compounder_count} compounder leader#{'s' unless compounder_count == 1} surfaced."
      end
    end

    def starter_line
      "#{@starter_candidates.size} starter candidate#{'s' unless @starter_candidates.size == 1} #{ @starter_candidates.size == 1 ? 'is' : 'are' } worth stalking."
    end

    def trap_line
      dominant = @categorized_traps.group_by { |row| row[:trap_category] }.max_by { |_category, rows| rows.size }
      return nil unless dominant

      "#{@categorized_traps.size} trap#{'s' unless @categorized_traps.size == 1} were mostly #{dominant.first.to_s.humanize.downcase}."
    end

    def downgrade_line
      "Most other names were downgraded by weak edge, limited upside, or missing fields." 
    end
  end
end
