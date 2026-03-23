module Signals
  class ChloeBriefBuilder
    MAX_WATCH_CANDIDATES = 5
    MAX_INTERESTING_SKIPS = 2

    def initialize(analyses:)
      @analyses = Array(analyses).compact
      @date = @analyses.first&.analysis_date || Date.current
    end

    def summary
      {
        analysis_date: @date,
        total_signals: @analyses.size,
        buy_now_count: @analyses.count(&:buy_now_recommendation?),
        watch_count: @analyses.count(&:watch_recommendation?),
        skip_count: @analyses.count(&:skip_recommendation?),
        real_quote_count: eligible_quote_rows.count { |row| row[:fallback_used] != true && row[:quote_quality] == "ok" },
        fallback_quote_count: eligible_quote_rows.count { |row| row[:fallback_used] == true || row[:quote_quality] == "fallback" },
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

        (buy_now + watch + interesting_skip).uniq(&:id)
      end
    end

    def excluded_summary
      {
        fallback_or_suspect_count: @analyses.count { |analysis| fallback_or_suspect?(analysis) },
        incomplete_count: @analyses.count(&:data_incomplete?),
        weak_skip_count: @analyses.count { |analysis| analysis.skip_recommendation? && analysis.deterministic_score.to_f < 55 }
      }
    end

    def preview_rows
      selected_analyses.map do |analysis|
        recommendation = analysis.signal_recommendation
        {
          symbol: recommendation.symbol,
          recommendation: analysis.recommendation,
          confidence: analysis.confidence,
          deterministic_score: analysis.deterministic_score&.to_f,
          momentum_score: analysis.momentum_score&.to_f,
          breakout_score: analysis.breakout_score&.to_f,
          entry_score: recommendation.entry_score,
          win_rate: recommendation.win_rate&.to_f,
          entry_price: recommendation.chartinglens_entry_price&.to_f,
          current_price: recommendation.last_price&.to_f,
          target_price: recommendation.target_price&.to_f,
          stop_price: recommendation.stop_loss_price&.to_f,
          reward_risk_ratio: analysis.reward_risk_ratio&.to_f,
          paper_return_pct: analysis.paper_return_pct&.to_f,
          open_trade: analysis.has_open_trade?,
          quote_quality: analysis.metadata_json["quote_quality"],
          summary: analysis.summary,
          good_reasons: analysis.good_reasons_list,
          bad_reasons: analysis.bad_reasons_list,
          what_to_watch: analysis.what_to_watch_list
        }
      end
    end

    def to_text
      lines = []
      lines << "Signal Journal Chloe Brief"
      lines << "Date: #{summary[:analysis_date]}"
      lines << "Signals analyzed: #{summary[:total_signals]}"
      lines << "Buy now: #{summary[:buy_now_count]}"
      lines << "Watch: #{summary[:watch_count]}"
      lines << "Skip: #{summary[:skip_count]}"
      lines << "Real quotes: #{summary[:real_quote_count]}/#{summary[:total_signals]}"
      lines << "Fallback quotes: #{summary[:fallback_quote_count]}/#{summary[:total_signals]}"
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
      lines << "Please rank the best candidates for action, explain why each is attractive or risky, and identify which are watch-only versus potential action."
      lines.join("\n")
    end

    private

    def preferred_pool
      @preferred_pool ||= @analyses.reject do |analysis|
        fallback_or_suspect?(analysis) || analysis.data_incomplete?
      end
    end

    def eligible_quote_rows
      @analyses.map do |analysis|
        {
          quote_quality: analysis.metadata_json["quote_quality"],
          fallback_used: analysis.metadata_json["quote_fallback_used"] == true
        }
      end
    end

    def fallback_or_suspect?(analysis)
      metadata = analysis.metadata_json
      metadata["quote_fallback_used"] == true || metadata["quote_quality"].in?(%w[fallback suspect warning])
    end

    def candidate_lines(index:, analysis:)
      recommendation = analysis.signal_recommendation
      [
        "#{index}. #{recommendation.symbol}",
        "- Recommendation: #{analysis.recommendation}",
        "- Confidence: #{analysis.confidence}",
        "- Deterministic score: #{format_number(analysis.deterministic_score, 0)}",
        "- Momentum score: #{format_number(analysis.momentum_score, 0)}",
        "- Breakout score: #{format_number(analysis.breakout_score, 0)}",
        "- Entry score: #{recommendation.entry_score || 'n/a'}",
        "- Win rate: #{format_percent(recommendation.win_rate)}",
        "- Entry/current/target/stop: #{format_price(recommendation.chartinglens_entry_price)} / #{format_price(recommendation.last_price)} / #{format_price(recommendation.target_price)} / #{format_price(recommendation.stop_loss_price)}",
        "- Reward/risk: #{format_ratio(analysis.reward_risk_ratio)}",
        "- Paper return: #{format_percent(analysis.paper_return_pct)}",
        "- Open trade: #{analysis.has_open_trade? ? 'yes' : 'no'}",
        "- Quote quality: #{analysis.metadata_json['quote_quality'] || 'ok'}",
        "- Summary: #{analysis.summary}",
        "- Good reasons: #{join_list(analysis.good_reasons_list)}",
        "- Risks: #{join_list(analysis.bad_reasons_list)}",
        "- What to watch: #{join_list(analysis.what_to_watch_list)}",
        ""
      ]
    end

    def caution_section_lines
      lines = []
      return lines if excluded_summary.values.all?(&:zero?)

      lines << "Caution / excluded:"
      lines << "- Quote fallback or suspect rows excluded by default: #{excluded_summary[:fallback_or_suspect_count]}" if excluded_summary[:fallback_or_suspect_count].positive?
      lines << "- Incomplete-data rows excluded by default: #{excluded_summary[:incomplete_count]}" if excluded_summary[:incomplete_count].positive?
      lines << "- Weak-edge skips omitted to keep the brief concise: #{excluded_summary[:weak_skip_count]}" if excluded_summary[:weak_skip_count].positive?
      lines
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
  end
end
