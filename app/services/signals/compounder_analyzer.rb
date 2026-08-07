module Signals
  class CompounderAnalyzer
    def self.analyze(recommendation:, strategy_type:, quote_flags:, missing_fields:, trend:, return_profile:, compounder_metrics:, theme_score:, scorecard:)
      new(
        recommendation: recommendation,
        strategy_type: strategy_type,
        quote_flags: quote_flags,
        missing_fields: missing_fields,
        trend: trend,
        return_profile: return_profile,
        compounder_metrics: compounder_metrics,
        theme_score: theme_score,
        scorecard: scorecard
      ).analyze
    end

    def initialize(recommendation:, strategy_type:, quote_flags:, missing_fields:, trend:, return_profile:, compounder_metrics:, theme_score:, scorecard:)
      @recommendation = recommendation
      @strategy_type = strategy_type
      @quote_flags = quote_flags
      @missing_fields = missing_fields
      @trend = trend
      @return_profile = return_profile
      @compounder_metrics = compounder_metrics
      @theme_score = theme_score
      @scorecard = scorecard
    end

    def analyze
      ranking_score = @scorecard.total
      internal_recommendation = recommendation_for(ranking_score)
      provisional = provisional_due_to_quote_data?

      {
        deterministic_score: ranking_score,
        ranking_score: ranking_score,
        score_components: @scorecard.components,
        recommendation: internal_recommendation,
        confidence: confidence_for(ranking_score),
        buy_now_eligible: false,
        starter_candidate: false,
        starter_candidate_reasons: [],
        entry_timing: entry_timing,
        analysis_stage: provisional ? "provisional_#{internal_recommendation}" : internal_recommendation,
        momentum_score: nil,
        breakout_score: nil,
        pre_breakout_score: nil,
        compounder_score: @trend[:score],
        trend_quality_score: @compounder_metrics[:trend_quality_score],
        volatility_control_score: @compounder_metrics[:volatility_control_score],
        pullback_quality_score: @compounder_metrics[:pullback_quality_score],
        valuation_extension_score: @compounder_metrics[:valuation_extension_score],
        dividend_quality_score: @compounder_metrics[:dividend_quality_score],
        dividend_yield: @recommendation.dividend_yield&.to_f,
        dividend_growth_rate: @recommendation.dividend_growth_rate&.to_f,
        payout_ratio: @recommendation.payout_ratio&.to_f,
        years_of_dividend_growth: @recommendation.dividend_growth_years,
        price_return_1y: @return_profile[:price_return_1y],
        price_return_3y: @return_profile[:price_return_3y],
        total_return_1y: @return_profile[:total_return_1y],
        total_return_3y: @return_profile[:total_return_3y],
        summary: summary_for(internal_recommendation, ranking_score),
        good_reasons: good_reasons,
        bad_reasons: bad_reasons,
        what_to_watch: watch_items,
        momentum_notes: [],
        breakout_notes: @trend[:notes],
        momentum_flags: [],
        breakout_flags: [],
        trend_flags: @trend[:flags],
        time_series_source: @trend[:time_series_source],
        time_series_unavailable_reason: @trend[:time_series_unavailable_reason],
        explanation_payload: explanation_payload,
        provisional: provisional
      }
    end

    private

    def recommendation_for(score)
      if provisional_due_to_quote_data?
        return "watch" if score >= provisional_watch_threshold

        return "skip"
      end

      if trend_strategy?
        return "watch" if @quote_flags[:quote_quality] == "suspect"
        return "skip" if @trend[:trend_broken] && @trend[:erratic]
        return "watch" if score >= Signals::RecommendationAnalyzer::TREND_ACCUMULATE_MIN_SCORE
        return "watch" if score >= Signals::RecommendationAnalyzer::TREND_WATCH_MIN_SCORE

        "skip"
      else
        return "watch" if @quote_flags[:quote_quality] == "suspect"
        return "skip" if @trend[:yield_trap]
        return "buy_now" if score >= Signals::RecommendationAnalyzer::DIVIDEND_STRONG_MIN_SCORE
        return "watch" if score >= Signals::RecommendationAnalyzer::DIVIDEND_WATCH_MIN_SCORE

        "skip"
      end
    end

    def confidence_for(score)
      return "low" if provisional_due_to_quote_data?
      return "low" if @quote_flags[:quote_quality].in?(%w[fallback suspect])
      return "low" if @missing_fields.any?
      return "low" if @trend[:score].nil?
      return "high" if score >= 70 && @trend[:erratic] != true
      return "medium" if score >= 45

      "low"
    end

    def entry_timing
      return nil if provisional_due_to_quote_data?
      return "late" if @trend[:extended_above_trend]
      return "optimal" if @trend[:pullback_held] || (@trend[:above_20] && @trend[:above_50] && @trend[:moderate_volatility] && !@trend[:trend_broken])
      return "early" if @trend[:score].nil? || !@trend[:positive_trend] || !@trend[:pullback_held]

      "optimal"
    end

    def summary_for(recommendation_value, ranking_score)
      if provisional_due_to_quote_data?
        return "Structurally promising compounder, but quote timing is unavailable. Provisional score is #{ranking_score}, theme alignment is #{@theme_score}, and entry timing will stay unknown until prices refresh."
      end

      if trend_strategy?
        action = recommendation_value == "watch" && ranking_score >= Signals::RecommendationAnalyzer::TREND_ACCUMULATE_MIN_SCORE ? "accumulate" : display_recommendation(recommendation_value)
        "Trend compounder profile leans #{action}. Score is #{ranking_score}, trend quality is #{@compounder_metrics[:trend_quality_score] || 'n/a'}, one-year return is #{@return_profile[:price_return_1y] || 'n/a'}%, and theme alignment is #{@theme_score}."
      else
        action = display_recommendation(recommendation_value)
        "Dividend compounder profile leans #{action}. Score is #{ranking_score}, yield is #{@recommendation.dividend_yield || 'n/a'}%, total return is #{@return_profile[:total_return_1y] || 'n/a'}% over 1Y, and theme alignment is #{@theme_score}."
      end
    end

    def good_reasons
      reasons = []
      reasons << "Trend structure is constructive (#{@trend[:score]}/60)" if @trend[:score].to_i >= 35
      reasons << "Price is holding above the medium-term trend" if @trend[:above_20] || @trend[:above_50]
      reasons << "Recent pullback held and buyers reasserted control" if @trend[:pullback_held]
      reasons << "Higher-lows structure is intact" if @trend[:higher_lows]
      reasons << "Volatility is moderate for a compounder profile" if @trend[:moderate_volatility]
      reasons << "Quote data looks clean" if @quote_flags[:quote_quality] == "ok"
      reasons << "Structural ranking is still usable even though live timing data is unavailable" if provisional_due_to_quote_data?
      reasons << "Theme alignment reinforces the long-term thesis (#{@theme_score})" if @theme_score >= 15
      reasons << "One-year total return remains constructive at #{@return_profile[:total_return_1y].round(1)}%" if @return_profile[:total_return_1y].to_f >= 10
      reasons << "Three-year total return supports longer-term compounding at #{@return_profile[:total_return_3y].round(1)}%" if @return_profile[:total_return_3y].to_f >= 25
      if dividend_strategy?
        reasons << "Dividend yield is meaningful at #{@recommendation.dividend_yield.to_f.round(2)}%" if @recommendation.dividend_yield.to_d >= 2.0
        reasons << "Dividend growth streak is solid at #{@recommendation.dividend_growth_years} years" if @recommendation.dividend_growth_years.to_i >= 10
        reasons << "Long dividend growth history strengthens the quality profile" if @recommendation.dividend_growth_years.to_i >= 25
        reasons << "Payout ratio looks sustainable at #{@recommendation.payout_ratio.to_f.round(1)}%" if @recommendation.payout_ratio.present? && @recommendation.payout_ratio.to_d <= 70
        reasons << "Price trend still supports compounding rather than pure yield" if @trend[:positive_trend] || @trend[:above_50]
      end
      reasons.presence || ["Some compounder qualities are present, but the structure is still mixed"]
    end

    def bad_reasons
      reasons = []
      reasons << "Quote data may be unreliable" if @quote_flags[:quote_quality] == "suspect"
      reasons << "Live quote data is unavailable, so entry timing is provisional" if provisional_due_to_quote_data?
      reasons << "Trend history is limited, so confidence is capped" if @trend[:score].nil?
      reasons << "Price action looks erratic for a steady compounder" if @trend[:erratic]
      reasons << "Price is below medium-term trend support" if @trend[:trend_broken]
      reasons << "Pullbacks have not clearly held yet" unless @trend[:pullback_held]
      reasons << "Price looks extended above trend support" if @trend[:extended_above_trend]
      if dividend_strategy?
        reasons << "Dividend yield data is missing" if @recommendation.dividend_yield.blank?
        reasons << "Yield looks elevated while price action is weakening, which raises yield-trap risk" if @trend[:yield_trap]
        reasons << "Payout ratio is high enough to limit flexibility" if @recommendation.payout_ratio.present? && @recommendation.payout_ratio.to_d > 80
        reasons << "Price action is deteriorating instead of compounding" if @trend[:trend_broken] || @trend[:erratic]
      end
      reasons.presence || ["No severe compounder red flag stood out"]
    end

    def watch_items
      watches = []
      watches << "Confirm quote quality before leaning on the trend read" if @quote_flags[:quote_quality] != "ok"
      watches << "Refresh prices before making entry-timing decisions" if provisional_due_to_quote_data?
      watches << "Watch for price to reclaim the 20-day and 50-day trend lines" unless @trend[:above_20] && @trend[:above_50]
      watches << "Watch the next pullback to see whether higher lows keep holding" unless @trend[:higher_lows]
      watches << "Wait for calmer action before treating this as a compounding name" if @trend[:erratic]
      watches << "Avoid chasing extension too far above trend support" if @trend[:extended_above_trend]
      if dividend_strategy?
        watches << "Verify the current yield before leaning on the dividend case" if @recommendation.dividend_yield.blank?
        watches << "Avoid treating yield alone as the thesis if trend quality keeps slipping" if @trend[:yield_trap]
      elsif @recommendation.theme == "asset_ownership"
        watches << "Check whether the theme thesis is still tied to durable asset ownership or infrastructure spend"
      end
      watches.presence || ["Keep monitoring the compounder trend for continuation rather than chasing strength"]
    end

    def explanation_payload
      {
        display_recommendation: display_recommendation(recommendation_for(@scorecard.total)),
        trend_quality: {
          score: @compounder_metrics[:trend_quality_score],
          status: trend_quality_status,
          drivers: explanation_drivers(%i[above_20 above_50 pullback_held higher_lows])
        },
        volatility_control: {
          score: @compounder_metrics[:volatility_control_score],
          status: volatility_status,
          moderate_volatility: @trend[:moderate_volatility],
          erratic: @trend[:erratic]
        },
        theme_alignment: {
          score: @theme_score,
          status: @theme_score >= 15 ? "supportive" : (@theme_score.positive? ? "modest" : "neutral")
        },
        valuation_extension: {
          score: @compounder_metrics[:valuation_extension_score],
          status: provisional_due_to_quote_data? ? "timing_unknown" : valuation_extension_status,
          extended_above_trend: @trend[:extended_above_trend],
          entry_timing: entry_timing
        },
        quote_status: @quote_flags[:quote_quality],
        provisional: provisional_due_to_quote_data?,
        return_profile: @return_profile,
        dividend_support: dividend_strategy? ? dividend_support_payload : nil
      }.compact
    end

    def dividend_support_payload
      {
        dividend_yield: @recommendation.dividend_yield&.to_f,
        dividend_growth_rate: @recommendation.dividend_growth_rate&.to_f,
        dividend_growth_years: @recommendation.dividend_growth_years,
        payout_ratio: @recommendation.payout_ratio&.to_f,
        dividend_quality_score: @compounder_metrics[:dividend_quality_score],
        yield_trap: @trend[:yield_trap]
      }
    end

    def trend_quality_status
      return "limited" if @trend[:score].nil?
      return "strong" if @trend[:score].to_i >= 35
      return "forming" if @trend[:positive_trend]

      "unclear"
    end

    def volatility_status
      return "erratic" if @trend[:erratic]
      return "controlled" if @trend[:moderate_volatility]

      "mixed"
    end

    def valuation_extension_status
      return "extended" if @trend[:extended_above_trend]
      return "supported_pullback" if @trend[:pullback_held]

      "neutral"
    end

    def explanation_drivers(keys)
      keys.filter_map do |key|
        case key
        when :above_20 then "Above 20-day" if @trend[:above_20]
        when :above_50 then "Above 50-day" if @trend[:above_50]
        when :pullback_held then "Pullback held" if @trend[:pullback_held]
        when :higher_lows then "Higher lows" if @trend[:higher_lows]
        end
      end
    end

    def display_recommendation(recommendation_value)
      case @strategy_type
      when "trend_compounder", "theme_watchlist"
        recommendation_value == "skip" ? "avoid" : "accumulate"
      when "dividend_compounder"
        recommendation_value == "buy_now" ? "strong_compounder" : (recommendation_value == "watch" ? "watch" : "avoid")
      else
        recommendation_value
      end
    end

    def trend_strategy?
      @strategy_type.in?(%w[trend_compounder theme_watchlist])
    end

    def dividend_strategy?
      @strategy_type == "dividend_compounder"
    end

    def provisional_due_to_quote_data?
      @quote_flags[:quote_quality].in?(%w[fallback stale missing warning])
    end

    def provisional_watch_threshold
      trend_strategy? ? Signals::RecommendationAnalyzer::TREND_WATCH_MIN_SCORE : Signals::RecommendationAnalyzer::DIVIDEND_WATCH_MIN_SCORE
    end
  end
end
