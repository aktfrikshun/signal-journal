module Signals
  class ChloeBriefBuilder
    MAX_WATCH_CANDIDATES = 5
    MAX_INTERESTING_SKIPS = 2

    def initialize(analyses:, title: "Signal Journal Chloe Brief", prompt_focus: nil)
      @analyses = Array(analyses).compact
      @date = @analyses.first&.analysis_date || Date.current
      @title = title
      @prompt_focus = prompt_focus.presence || "Please rank the best candidates for action, explain why each is attractive or risky, and identify which are watch-only versus potential action."
    end

    def summary
      quote_status_counts = eligible_quote_rows.group_by { |row| row[:quote_status] }.transform_values(&:count)

      {
        title: @title,
        analysis_date: @date,
        total_signals: @analyses.size,
        buy_now_count: @analyses.count(&:buy_now_recommendation?),
        starter_candidate_count: @analyses.count(&:starter_candidate?),
        watch_count: @analyses.count(&:watch_recommendation?),
        skip_count: @analyses.count(&:skip_recommendation?),
        strategy_counts: @analyses.group_by(&:strategy_type).transform_values(&:count),
        strategy_group_counts: @analyses.group_by(&:strategy_group).transform_values(&:count).compact,
        theme_counts: @analyses.group_by(&:theme).transform_values(&:count),
        real_quote_count: quote_status_counts["real"].to_i,
        fallback_quote_count: quote_status_counts["fallback"].to_i,
        stale_quote_count: quote_status_counts["stale"].to_i,
        missing_quote_count: quote_status_counts["missing"].to_i,
        suspect_quote_count: quote_status_counts["suspect"].to_i,
        provisional_compounder_count: degraded_compounder_pool.size,
        latest_price_update_at: @analyses.map { |analysis| analysis.signal_recommendation.latest_price_at }.compact.max
      }
    end

    def selected_analyses
      @selected_analyses ||= begin
        buy_now = preferred_pool.select(&:buy_now_recommendation?).sort_by { |analysis| -analysis.ranking_score.to_f }
        watch = preferred_pool.select(&:watch_recommendation?).sort_by { |analysis| -analysis.ranking_score.to_f }.first(MAX_WATCH_CANDIDATES)
        interesting_skip = preferred_pool.select(&:skip_recommendation?)
          .select { |analysis| analysis.deterministic_score.to_f >= 55 }
          .sort_by { |analysis| -analysis.ranking_score.to_f }
          .first(MAX_INTERESTING_SKIPS)

        selected = (buy_now + watch + interesting_skip).uniq(&:id)
        selected = (selected + degraded_compounder_pool.first(MAX_WATCH_CANDIDATES)).uniq(&:id) if selected.empty? || selected.size < 3
        selected
      end
    end

    def excluded_summary
      {
        fallback_or_suspect_count: @analyses.count { |analysis| fallback_or_suspect?(analysis) },
        stale_or_missing_count: @analyses.count { |analysis| stale_or_missing_quote?(analysis) },
        incomplete_count: @analyses.count(&:data_incomplete?),
        weak_skip_count: @analyses.count { |analysis| analysis.skip_recommendation? && analysis.deterministic_score.to_f < 55 }
      }
    end

    def preview_rows
      selected_analyses.map { |analysis| build_row(analysis) }
    end

    def structured_payload
      {
        top_opportunities: top_opportunities,
        avoid_traps: avoid_traps,
        emerging_trends: emerging_trends
      }
    end

    def to_text
      lines = []
      lines << @title
      lines << "Date: #{summary[:analysis_date]}"
      lines << "Signals analyzed: #{summary[:total_signals]}"
      lines << "Buy now: #{summary[:buy_now_count]}"
      lines << "Starter candidates: #{summary[:starter_candidate_count]}"
      lines << "Watch: #{summary[:watch_count]}"
      lines << "Skip: #{summary[:skip_count]}"
      lines << "By strategy group: #{count_line(summary[:strategy_group_counts])}"
      lines << "By strategy: #{count_line(summary[:strategy_counts])}"
      lines << "By theme: #{count_line(summary[:theme_counts])}"
      lines << "Real quotes: #{summary[:real_quote_count]}/#{summary[:total_signals]}"
      lines << "Fallback quotes: #{summary[:fallback_quote_count]}/#{summary[:total_signals]}"
      lines << "Stale quotes: #{summary[:stale_quote_count]}/#{summary[:total_signals]}"
      lines << "Missing quotes: #{summary[:missing_quote_count]}/#{summary[:total_signals]}"
      lines << "Latest price update: #{formatted_timestamp(summary[:latest_price_update_at])}"
      lines << ""
      lines << "Top candidates:"

      if selected_analyses.empty?
        lines << "No concise candidate set is available yet. Run Analyze Today after prices are refreshed."
      else
        selected_analyses.each_with_index do |analysis, index|
          lines.concat(candidate_lines(index: index + 1, analysis: analysis))
        end
      end

      caution_lines = caution_section_lines
      lines << "" if caution_lines.any?
      lines.concat(caution_lines)
      lines << ""
      lines << @prompt_focus
      lines.join("\n")
    end

    private

    def preferred_pool
      @preferred_pool ||= @analyses.reject do |analysis|
        analysis.data_incomplete? || suspect_quote?(analysis) || (trade_setup?(analysis) && non_real_quote?(analysis))
      end
    end

    def degraded_compounder_pool
      @degraded_compounder_pool ||= @analyses
        .select { |analysis| analysis.strategy_group == "compounder" && stale_or_missing_quote?(analysis) && !analysis.data_incomplete? }
        .select { |analysis| analysis.ranking_score.to_f >= 45 || analysis.theme_alignment_score.to_f >= 15 }
        .sort_by { |analysis| [-analysis.ranking_score.to_f, -analysis.theme_alignment_score.to_f, analysis.signal_recommendation.symbol.to_s] }
    end

    def top_opportunities
      preferred_pool
        .select { |analysis| elite_opportunity?(analysis) && analysis.entry_timing == "optimal" }
        .sort_by { |analysis| [-analysis.ranking_score.to_f, analysis.signal_recommendation.symbol.to_s] }
        .first(5)
        .map { |analysis| build_row(analysis).merge(category: "top_opportunity") }
    end

    def avoid_traps
      @analyses
        .select { |analysis| trap_candidate?(analysis) }
        .sort_by { |analysis| [analysis.entry_timing == "late" ? 0 : 1, -analysis.ranking_score.to_f, analysis.signal_recommendation.symbol.to_s] }
        .first(5)
        .map { |analysis| build_row(analysis).merge(category: "avoid_trap") }
    end

    def emerging_trends
      preferred_pool
        .group_by { |analysis| [analysis.theme.presence || "general", analysis.signal_recommendation.sub_theme.presence || "unknown"] }
        .map do |(theme, sub_theme), analyses|
          next if analyses.size < 2

          {
            theme: theme,
            sub_theme: sub_theme,
            count: analyses.size,
            average_ranking_score: average_score_for(analyses),
            symbols: analyses.sort_by { |analysis| -analysis.ranking_score.to_f }.map { |analysis| analysis.signal_recommendation.symbol }.first(5)
          }
        end
        .compact
        .sort_by { |group| [-group[:count], -group[:average_ranking_score].to_f, group[:theme].to_s, group[:sub_theme].to_s] }
        .first(5)
    end

    def eligible_quote_rows
      @analyses.map do |analysis|
        {
          quote_quality: analysis.metadata_json["quote_quality"],
          quote_status: analysis.metadata_json["quote_status"].presence || normalized_quote_status(analysis.metadata_json["quote_quality"]),
          fallback_used: analysis.metadata_json["quote_fallback_used"] == true
        }
      end
    end

    def fallback_or_suspect?(analysis)
      metadata = analysis.metadata_json
      metadata["quote_fallback_used"] == true || metadata["quote_quality"].in?(%w[fallback suspect warning])
    end

    def stale_or_missing_quote?(analysis)
      analysis.metadata_json["quote_quality"].in?(%w[stale missing warning]) ||
        analysis.metadata_json["quote_status"].in?(%w[stale missing])
    end

    def non_real_quote?(analysis)
      analysis.metadata_json["quote_status"].in?(%w[fallback stale missing suspect]) ||
        analysis.metadata_json["quote_quality"].in?(%w[fallback stale missing suspect warning])
    end

    def suspect_quote?(analysis)
      analysis.metadata_json["quote_status"] == "suspect" || analysis.metadata_json["quote_quality"] == "suspect"
    end

    def elite_opportunity?(analysis)
      analysis.buy_now_recommendation? ||
        (
          analysis.watch_recommendation? &&
          analysis.ranking_score.to_f >= 65 &&
          analysis.confidence.in?(%w[high medium])
        )
    end

    def trap_candidate?(analysis)
      analysis.entry_timing == "late" ||
        analysis.skip_recommendation? ||
        fallback_or_suspect?(analysis) ||
        analysis.ranking_score.to_f < 45
    end

    def trade_setup?(analysis)
      analysis.strategy_group == "trade_setup"
    end

    def build_row(analysis)
      recommendation = analysis.signal_recommendation
      {
        signal_recommendation_id: recommendation.id,
        symbol: recommendation.symbol,
        tier: analysis.tier,
        strategy_group: analysis.strategy_group,
        strategy_type: analysis.strategy_type,
        theme: analysis.theme,
        sub_theme: recommendation.sub_theme,
        recommendation: analysis.recommendation,
        display_recommendation: analysis.display_recommendation,
        confidence: analysis.confidence,
        deterministic_score: analysis.deterministic_score&.to_f,
        ranking_score: analysis.ranking_score&.to_f,
        momentum_score: analysis.momentum_score&.to_f,
        breakout_score: analysis.breakout_score&.to_f,
        pre_breakout_score: analysis.pre_breakout_score&.to_f,
        compounder_score: analysis.compounder_score&.to_f,
        trend_quality_score: analysis.trend_quality_score&.to_f,
        volatility_control_score: analysis.volatility_control_score&.to_f,
        pullback_quality_score: analysis.pullback_quality_score&.to_f,
        valuation_extension_score: analysis.valuation_extension_score&.to_f,
        dividend_quality_score: analysis.dividend_quality_score&.to_f,
        theme_alignment_score: analysis.theme_alignment_score&.to_f,
        starter_candidate: analysis.starter_candidate?,
        starter_candidate_reasons: analysis.starter_candidate_reasons_list,
        entry_score: recommendation.entry_score,
        win_rate: recommendation.win_rate&.to_f,
        entry_price: recommendation.chartinglens_entry_price&.to_f,
        current_price: recommendation.last_price&.to_f,
        target_price: recommendation.target_price&.to_f,
        stop_price: recommendation.stop_loss_price&.to_f,
        reward_risk_ratio: analysis.reward_risk_ratio&.to_f,
        paper_return_pct: analysis.paper_return_pct&.to_f,
        dividend_yield: recommendation.dividend_yield&.to_f,
        dividend_growth_rate: recommendation.dividend_growth_rate&.to_f,
        dividend_growth_years: recommendation.dividend_growth_years,
        payout_ratio: recommendation.payout_ratio&.to_f,
        price_return_1y: analysis.price_return_1y&.to_f,
        price_return_3y: analysis.price_return_3y&.to_f,
        total_return_1y: analysis.total_return_1y&.to_f,
        total_return_3y: analysis.total_return_3y&.to_f,
        open_trade: analysis.has_open_trade?,
        quote_quality: analysis.metadata_json["quote_quality"],
        quote_status: analysis.metadata_json["quote_status"] || normalized_quote_status(analysis.metadata_json["quote_quality"]),
        provisional: analysis.metadata_json["provisional"] == true || stale_or_missing_quote?(analysis),
        entry_timing: analysis.entry_timing,
        compounder_explanation: analysis.metadata_json["compounder_explanation"] || {},
        summary: analysis.summary,
        good_reasons: analysis.good_reasons_list,
        bad_reasons: analysis.bad_reasons_list,
        what_to_watch: analysis.what_to_watch_list
      }
    end

    def candidate_lines(index:, analysis:)
      recommendation = analysis.signal_recommendation
      lines = [
        "#{index}. #{recommendation.symbol}",
        "- Strategy group: #{analysis.strategy_group.to_s.humanize.presence || 'Other'}",
        "- Strategy: #{analysis.strategy_type.to_s.humanize}",
        "- Theme: #{analysis.theme.to_s.humanize} / #{recommendation.sub_theme.to_s.humanize}",
        "- Recommendation: #{analysis.display_recommendation}",
        "- Starter candidate: #{analysis.starter_candidate? ? 'yes' : 'no'}",
        "- Confidence: #{analysis.confidence}",
        "- Deterministic score: #{format_number(analysis.deterministic_score, 0)}",
        "- Compounder score: #{format_number(analysis.compounder_score, 0)}",
        "- Theme alignment: #{format_number(analysis.theme_alignment_score, 0)}",
        "- Quote quality: #{analysis.metadata_json['quote_quality'] || 'ok'}",
        "- Quote status: #{analysis.metadata_json['quote_status'] || normalized_quote_status(analysis.metadata_json['quote_quality'])}",
        "- Summary: #{analysis.summary}",
        "- Good reasons: #{join_list(analysis.good_reasons_list)}",
        "- Risks: #{join_list(analysis.bad_reasons_list)}",
        "- What to watch: #{join_list(analysis.what_to_watch_list)}"
      ]

      if analysis.strategy_type == "breakout_trade"
        lines.insert(7, "- Momentum score: #{format_number(analysis.momentum_score, 0)}")
        lines.insert(8, "- Breakout score: #{format_number(analysis.breakout_score, 0)}")
        lines.insert(9, "- Pre-breakout score: #{format_number(analysis.pre_breakout_score, 0)}")
        lines.insert(11, "- Entry score: #{recommendation.entry_score || 'n/a'}")
        lines.insert(12, "- Win rate: #{format_percent(recommendation.win_rate)}")
        lines.insert(13, "- Entry/current/target/stop: #{format_price(recommendation.chartinglens_entry_price)} / #{format_price(recommendation.last_price)} / #{format_price(recommendation.target_price)} / #{format_price(recommendation.stop_loss_price)}")
        lines.insert(14, "- Reward/risk: #{format_ratio(analysis.reward_risk_ratio)}")
        lines.insert(15, "- Paper return: #{format_percent(analysis.paper_return_pct)}")
      else
        lines.insert(7, "- Current price: #{format_price(recommendation.last_price)}")
      end

      if analysis.strategy_type == "dividend_compounder"
        lines.insert(8, "- Dividend yield: #{format_percent(recommendation.dividend_yield)}")
        lines.insert(9, "- Dividend growth years: #{recommendation.dividend_growth_years || 'n/a'}")
        lines.insert(10, "- Dividend growth rate: #{format_percent(recommendation.dividend_growth_rate)}")
        lines.insert(11, "- Payout ratio: #{format_percent(recommendation.payout_ratio)}")
      end

      if analysis.strategy_type.in?(%w[trend_compounder dividend_compounder theme_watchlist])
        explanation = analysis.metadata_json["compounder_explanation"] || {}
        lines.insert(8, "- Entry timing: #{analysis.entry_timing.to_s.humanize.presence || 'Timing unknown'}")
        lines.insert(9, "- Compounder lens: #{compounder_lens_line(explanation)}")
        lines.insert(10, "- 1Y / 3Y total return: #{format_percent(analysis.total_return_1y)} / #{format_percent(analysis.total_return_3y)}")
        lines.insert(11, "- Provisional: #{analysis.metadata_json['provisional'] == true || stale_or_missing_quote?(analysis) ? 'yes' : 'no'}")
      end

      lines.insert(-2, "- Starter candidate reasons: #{join_list(analysis.starter_candidate_reasons_list)}") if analysis.starter_candidate?

      lines << ""
      lines
    end

    def caution_section_lines
      lines = []
      return lines if excluded_summary.values.all?(&:zero?)

      lines << "Caution / excluded:"
      lines << "- Quote fallback or suspect rows excluded by default: #{excluded_summary[:fallback_or_suspect_count]}" if excluded_summary[:fallback_or_suspect_count].positive?
      lines << "- Stale or missing quote rows kept provisional when structural ranking stayed useful: #{excluded_summary[:stale_or_missing_count]}" if excluded_summary[:stale_or_missing_count].positive?
      lines << "- Incomplete-data rows excluded by default: #{excluded_summary[:incomplete_count]}" if excluded_summary[:incomplete_count].positive?
      lines << "- Weak-edge skips omitted to keep the brief concise: #{excluded_summary[:weak_skip_count]}" if excluded_summary[:weak_skip_count].positive?
      lines
    end

    def count_line(values)
      values.reject { |key, count| key.blank? || count.zero? }.map { |key, count| "#{key.to_s.humanize}: #{count}" }.join(", ").presence || "n/a"
    end

    def format_price(value)
      return "n/a" if value.blank?

      format("$%.2f", value.to_f)
    end

    def format_percent(value)
      return "n/a" if value.blank?

      format("%.1f%%", value.to_f)
    end

    def format_ratio(value)
      return "n/a" if value.blank?

      format("%.2fx", value.to_f)
    end

    def format_number(value, precision)
      return "n/a" if value.blank?

      format("%.#{precision}f", value.to_f)
    end

    def formatted_timestamp(value)
      return "n/a" if value.blank?

      value.in_time_zone.strftime("%Y-%m-%d %H:%M")
    end

    def join_list(items)
      list = Array(items).reject(&:blank?)
      list.any? ? list.join("; ") : "n/a"
    end

    def compounder_lens_line(explanation)
      return "n/a" if explanation.blank?

      [
        "Trend quality: #{explanation.dig('trend_quality', 'status') || 'n/a'}",
        "Volatility: #{explanation.dig('volatility_control', 'status') || 'n/a'}",
        "Theme: #{explanation.dig('theme_alignment', 'status') || 'n/a'}",
        "Extension: #{explanation.dig('valuation_extension', 'status') || 'n/a'}"
      ].join("; ")
    end

    def average_score_for(analyses)
      return nil if analyses.empty?

      (analyses.sum { |analysis| analysis.ranking_score.to_f } / analyses.size).round(2)
    end

    def normalized_quote_status(value)
      case value.to_s
      when "", "ok"
        "real"
      when "warning"
        "stale"
      else
        value.to_s
      end
    end
  end
end
