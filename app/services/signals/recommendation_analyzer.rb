module Signals
  class RecommendationAnalyzer
    # Scoring contract:
    # - `ranking_score` is the canonical overall score that downstream ranking should use.
    # - `deterministic_score` remains as the legacy outward-facing score and currently
    #   matches `ranking_score` so existing behavior stays stable.
    # - Strategy-specific component scores (`breakout_score`, `compounder_score`,
    #   `momentum_score`, `theme_alignment_score`) remain explanatory inputs.
    # - Each strategy builds a scorecard made of named components so the overall score
    #   is easier to reason about and test without changing thresholds.
    BUY_NOW_MIN_SCORE = 70
    WATCH_MIN_SCORE = 45
    BUY_NOW_MIN_REWARD_RISK = 2.0
    BUY_NOW_MIN_MOMENTUM = 20
    BUY_NOW_MIN_BREAKOUT = 20
    STARTER_MIN_SCORE = 55
    STARTER_MIN_MOMENTUM = 25
    STARTER_MIN_BREAKOUT = 10
    STARTER_MIN_REWARD_RISK = 1.8
    STARTER_MIN_ENTRY_SCORE = 75
    STALE_SIGNAL_DAYS = 14
    LOW_CONFIDENCE_RANKING_PENALTY = 15
    EXCEPTIONAL_THEME_REASON_THRESHOLD = 25
    EXCEPTIONAL_SCORE_REASON_THRESHOLD = 85
    TREND_ACCUMULATE_MIN_SCORE = 65
    TREND_WATCH_MIN_SCORE = 45
    DIVIDEND_STRONG_MIN_SCORE = 70
    DIVIDEND_WATCH_MIN_SCORE = 50

    SCORE_WEIGHTS = {
      strong_entry_score: 25,
      good_win_rate: 15,
      strong_analyst_upside: 15,
      favorable_reward_risk: 20,
      good_entry_zone: 10,
      near_target_penalty: -20,
      missing_fields_penalty: -20,
      open_trade_penalty: -15,
      invalidated_penalty: -10
    }.freeze

    def self.analyze(recommendations:, quote_quality_summary: nil, time_series_fetcher: MarketData::TimeSeriesFetcher)
      new(recommendations, quote_quality_summary: quote_quality_summary, time_series_fetcher: time_series_fetcher).analyze
    end

    def initialize(recommendations, quote_quality_summary: nil, time_series_fetcher: MarketData::TimeSeriesFetcher)
      @recommendations = recommendations
      @quote_quality_summary = quote_quality_summary || { per_symbol: {}, warnings: [], status: "ok" }
      @time_series_fetcher = time_series_fetcher
      @time_series_cache = {}
    end

    def analyze
      @recommendations.map { |rec| analyze_single(rec) }
    end

    private

    def analyze_single(rec)
      strategy_type = rec.strategy_type.presence || "breakout_trade"
      quote_flags = quote_flags_for(rec)
      missing_fields = identify_missing_fields(rec, strategy_type)
      has_open_trade = rec.trade&.state_open? || false
      metrics = compute_metrics(rec, quote_flags: quote_flags)
      theme_score = Signals::ThemePolicy.score(rec)

      strategy_result = case strategy_type
      when "breakout_trade"
        analyze_breakout_strategy(rec, metrics:, missing_fields:, has_open_trade:, quote_flags:, theme_score:)
      when "trend_compounder", "theme_watchlist"
        analyze_trend_strategy(rec, strategy_type:, metrics:, missing_fields:, has_open_trade:, quote_flags:, theme_score:)
      when "dividend_compounder"
        analyze_dividend_strategy(rec, metrics:, missing_fields:, has_open_trade:, quote_flags:, theme_score:)
      else
        analyze_breakout_strategy(rec, metrics:, missing_fields:, has_open_trade:, quote_flags:, theme_score:)
      end

      build_result(
        rec,
        strategy_type: strategy_type,
        metrics: metrics,
        missing_fields: missing_fields,
        has_open_trade: has_open_trade,
        quote_flags: quote_flags,
        theme_score: theme_score,
        strategy_result: strategy_result
      )
    end

    def build_result(rec, strategy_type:, metrics:, missing_fields:, has_open_trade:, quote_flags:, theme_score:, strategy_result:)
      {
        signal_recommendation_id: rec.id,
        symbol: rec.symbol,
        recommendation_date: rec.recommendation_date,
        strategy_type: strategy_type,
        theme: rec.theme,
        sub_theme: rec.sub_theme,
        entry_score: rec.entry_score,
        win_rate: decimal_or_nil(rec.win_rate),
        analyst_upside: decimal_or_nil(rec.analyst_upside),
        chartinglens_entry_price: decimal_or_nil(rec.chartinglens_entry_price),
        entry_price: decimal_or_nil(rec.chartinglens_entry_price),
        target_price: decimal_or_nil(rec.target_price),
        stop_loss_price: decimal_or_nil(rec.stop_loss_price),
        support_price: decimal_or_nil(rec.support_price),
        resistance_price: decimal_or_nil(rec.resistance_price),
        held_days: rec.held_days,
        last_price: decimal_or_nil(rec.last_price),
        dividend_yield: decimal_or_nil(rec.dividend_yield),
        dividend_growth_rate: decimal_or_nil(rec.dividend_growth_rate),
        payout_ratio: decimal_or_nil(rec.payout_ratio),
        dividend_growth_years: rec.dividend_growth_years,
        recommendation: strategy_result[:recommendation],
        confidence: strategy_result[:confidence],
        deterministic_score: strategy_result[:deterministic_score],
        ranking_score: strategy_result[:ranking_score],
        momentum_score: strategy_result[:momentum_score],
        breakout_score: strategy_result[:breakout_score],
        pre_breakout_score: strategy_result[:pre_breakout_score],
        compounder_score: strategy_result[:compounder_score],
        trend_quality_score: strategy_result[:trend_quality_score],
        volatility_control_score: strategy_result[:volatility_control_score],
        pullback_quality_score: strategy_result[:pullback_quality_score],
        valuation_extension_score: strategy_result[:valuation_extension_score],
        dividend_quality_score: strategy_result[:dividend_quality_score],
        theme_alignment_score: theme_score,
        price_return_1y: strategy_result[:price_return_1y],
        price_return_3y: strategy_result[:price_return_3y],
        total_return_1y: strategy_result[:total_return_1y],
        total_return_3y: strategy_result[:total_return_3y],
        buy_now_eligible: strategy_result[:buy_now_eligible],
        starter_candidate: strategy_result[:starter_candidate],
        starter_candidate_reasons: strategy_result[:starter_candidate_reasons],
        entry_timing: strategy_result[:entry_timing],
        analysis_stage: strategy_result[:analysis_stage],
        reward_risk_ratio: metrics[:reward_risk_ratio],
        paper_return_pct: metrics[:paper_return_pct],
        upside_pct: metrics[:upside_pct],
        downside_pct: metrics[:downside_pct],
        summary: strategy_result[:summary],
        good_reasons: strategy_result[:good_reasons],
        bad_reasons: strategy_result[:bad_reasons],
        what_to_watch: strategy_result[:what_to_watch],
        momentum_notes: strategy_result[:momentum_notes],
        breakout_notes: strategy_result[:breakout_notes],
        source: "rules",
        has_open_trade: has_open_trade,
        missing_fields: missing_fields,
        quote_status: quote_flags[:quote_quality],
        provisional: strategy_result[:provisional] == true,
        metadata: {
          strategy_type: strategy_type,
          theme: rec.theme,
          sub_theme: rec.sub_theme,
          asset_intensity_score: rec.asset_intensity_score,
          dividend_yield: decimal_or_nil(rec.dividend_yield),
          dividend_growth_rate: decimal_or_nil(rec.dividend_growth_rate),
          payout_ratio: decimal_or_nil(rec.payout_ratio),
          dividend_growth_years: rec.dividend_growth_years,
          trend_quality_score: strategy_result[:trend_quality_score],
          volatility_control_score: strategy_result[:volatility_control_score],
          pullback_quality_score: strategy_result[:pullback_quality_score],
          valuation_extension_score: strategy_result[:valuation_extension_score],
          dividend_quality_score: strategy_result[:dividend_quality_score],
          price_return_1y: strategy_result[:price_return_1y],
          price_return_3y: strategy_result[:price_return_3y],
          total_return_1y: strategy_result[:total_return_1y],
          total_return_3y: strategy_result[:total_return_3y],
          upside_pct: metrics[:upside_pct],
          downside_pct: metrics[:downside_pct],
          in_entry_zone: metrics[:in_entry_zone],
          near_target: metrics[:near_target],
          below_stop: metrics[:below_stop],
          has_open_trade: has_open_trade,
          missing_fields: missing_fields,
          quote_quality: quote_flags[:quote_quality],
          quote_status: quote_flags[:quote_quality],
          quote_provider: quote_flags[:provider],
          quote_fallback_used: quote_flags[:fallback_used],
          quote_warnings: quote_flags[:warnings],
          price_data_available: quote_flags[:price_data_available],
          timing_reliable: quote_flags[:timing_reliable],
          theme_alignment_score: theme_score,
          compounder_score: strategy_result[:compounder_score],
          breakout_trade_score: strategy_result[:breakout_score],
          ranking_score: strategy_result[:ranking_score],
          deterministic_score: strategy_result[:deterministic_score],
          score_components: strategy_result[:score_components],
          pre_breakout_score: strategy_result[:pre_breakout_score],
          starter_candidate: strategy_result[:starter_candidate],
          starter_candidate_reasons: strategy_result[:starter_candidate_reasons],
          entry_timing: strategy_result[:entry_timing],
          analysis_stage: strategy_result[:analysis_stage],
          trend_flags: strategy_result[:trend_flags],
          compounder_explanation: strategy_result[:explanation_payload],
          provisional: strategy_result[:provisional] == true,
          momentum_flags: strategy_result[:momentum_flags],
          breakout_flags: strategy_result[:breakout_flags],
          display_recommendation: display_recommendation(strategy_type, strategy_result[:recommendation]),
          time_series_source: strategy_result[:time_series_source],
          time_series_unavailable_reason: strategy_result[:time_series_unavailable_reason],
          buy_now_eligible: strategy_result[:buy_now_eligible],
          playbook_guardrails: strategy_result[:playbook_guardrails],
          batch_quote_status: @quote_quality_summary[:status],
          batch_quote_warnings: @quote_quality_summary[:warnings]
        }
      }
    end

    def analyze_breakout_strategy(rec, metrics:, missing_fields:, has_open_trade:, quote_flags:, theme_score:)
      readiness = breakout_readiness_for(rec, metrics:, missing_fields:, has_open_trade:, quote_flags:)
      scorecard = breakout_scorecard(rec, metrics, missing_fields, has_open_trade, theme_score)
      breakout_score = scorecard.total
      buy_now_eligible = breakout_buy_now_eligible?(rec, breakout_score, metrics, missing_fields, has_open_trade, quote_flags, readiness)
      recommendation = map_breakout_recommendation(breakout_score, metrics, quote_flags, readiness, buy_now_eligible)
      pre_breakout_score = compute_pre_breakout_score(rec, breakout_score, metrics, missing_fields, quote_flags, readiness)
      starter_candidate_reasons = collect_starter_candidate_reasons(rec, metrics, missing_fields, has_open_trade, quote_flags, readiness, recommendation, buy_now_eligible, pre_breakout_score)
      starter_candidate = starter_candidate?(rec, metrics, missing_fields, has_open_trade, quote_flags, readiness, recommendation, buy_now_eligible, pre_breakout_score)
      entry_timing = breakout_entry_timing(metrics, readiness, starter_candidate, buy_now_eligible)
      confidence = map_breakout_confidence(breakout_score, missing_fields, has_open_trade, quote_flags, buy_now_eligible, readiness)

      apply_playbook_guardrails(
        strategy_type: "breakout_trade",
        result: {
        deterministic_score: breakout_score,
        ranking_score: breakout_score,
        score_components: scorecard.components,
        recommendation: recommendation,
        confidence: confidence,
        buy_now_eligible: buy_now_eligible,
        starter_candidate: starter_candidate,
        starter_candidate_reasons: starter_candidate ? starter_candidate_reasons : [],
        entry_timing: entry_timing,
        analysis_stage: buy_now_eligible ? "buy_now" : (starter_candidate ? "starter_candidate" : recommendation),
        momentum_score: readiness[:momentum_score],
        breakout_score: readiness[:breakout_score],
        pre_breakout_score: pre_breakout_score,
        compounder_score: nil,
        summary: breakout_summary(recommendation, breakout_score, missing_fields, has_open_trade, readiness, starter_candidate: starter_candidate, pre_breakout_score: pre_breakout_score),
        good_reasons: breakout_good_reasons(rec, metrics, breakout_score, quote_flags, readiness, buy_now_eligible, theme_score, starter_candidate_reasons: starter_candidate_reasons, starter_candidate: starter_candidate),
        bad_reasons: breakout_bad_reasons(rec, metrics, missing_fields, has_open_trade, quote_flags, readiness, buy_now_eligible, breakout_score),
        what_to_watch: breakout_watch_items(rec, metrics, missing_fields, readiness, buy_now_eligible, quote_flags, starter_candidate: starter_candidate),
        momentum_notes: readiness[:momentum_notes],
        breakout_notes: readiness[:breakout_notes],
        momentum_flags: readiness[:momentum_flags],
        breakout_flags: readiness[:breakout_flags],
        trend_flags: [],
        time_series_source: readiness[:time_series_source],
        time_series_unavailable_reason: readiness[:time_series_unavailable_reason],
        playbook_guardrails: []
      },
        metrics: metrics,
        quote_flags: quote_flags,
        readiness: readiness,
        theme_score: theme_score
      )
    end

    def analyze_trend_strategy(rec, strategy_type:, metrics:, missing_fields:, has_open_trade:, quote_flags:, theme_score:)
      trend = trend_profile_for(rec, require_longer_history: false)
      return_profile = return_profile_for(rec)
      compounder_metrics = compounder_metrics_for(rec, strategy_type:, trend:, theme_score:)
      scorecard = trend_scorecard(missing_fields, quote_flags, trend, theme_score)
      analyze_compounder_strategy(
        recommendation: rec,
        strategy_type: strategy_type,
        quote_flags: quote_flags,
        missing_fields: missing_fields,
        trend: trend,
        return_profile: return_profile,
        compounder_metrics: compounder_metrics,
        theme_score: theme_score,
        scorecard: scorecard
      )
    end

    def analyze_dividend_strategy(rec, metrics:, missing_fields:, has_open_trade:, quote_flags:, theme_score:)
      trend = trend_profile_for(rec, require_longer_history: false)
      return_profile = return_profile_for(rec)
      compounder_metrics = compounder_metrics_for(rec, strategy_type: "dividend_compounder", trend:, theme_score:)
      scorecard = dividend_scorecard(rec, missing_fields, quote_flags, trend, theme_score)
      analyze_compounder_strategy(
        recommendation: rec,
        strategy_type: "dividend_compounder",
        quote_flags: quote_flags,
        missing_fields: missing_fields,
        trend: trend,
        return_profile: return_profile,
        compounder_metrics: compounder_metrics,
        theme_score: theme_score,
        scorecard: scorecard
      )
    end

    def analyze_compounder_strategy(recommendation:, strategy_type:, quote_flags:, missing_fields:, trend:, return_profile:, compounder_metrics:, theme_score:, scorecard:)
      apply_playbook_guardrails(
        strategy_type: strategy_type,
        result: Signals::CompounderAnalyzer.analyze(
        recommendation: recommendation,
        strategy_type: strategy_type,
        quote_flags: quote_flags,
        missing_fields: missing_fields,
        trend: trend,
        return_profile: return_profile,
        compounder_metrics: compounder_metrics,
        theme_score: theme_score,
        scorecard: scorecard
      ),
        metrics: nil,
        quote_flags: quote_flags,
        trend: trend,
        theme_score: theme_score
      )
    end

    def apply_playbook_guardrails(strategy_type:, result:, metrics:, quote_flags:, readiness: nil, trend: nil, theme_score:)
      guardrails = Array(result[:playbook_guardrails]).dup
      adjusted = result.dup

      if strategy_type == "breakout_trade" && breakout_confirmation_missing_for_buy_now?(adjusted, readiness)
        adjusted[:buy_now_eligible] = false
        adjusted[:recommendation] = "watch" if adjusted[:recommendation] == "buy_now"
        adjusted[:analysis_stage] = adjusted[:starter_candidate] ? "starter_candidate" : adjusted[:recommendation]
        guardrails << "No breakout confirmation: buy_now blocked"
      end

      if adjusted[:entry_timing] == "late"
        adjusted[:recommendation] = downgrade_recommendation(adjusted[:recommendation])
        adjusted[:buy_now_eligible] = false if strategy_type == "breakout_trade"
        adjusted[:starter_candidate] = false if strategy_type == "breakout_trade"
        adjusted[:starter_candidate_reasons] = [] if strategy_type == "breakout_trade"
        adjusted[:analysis_stage] = adjusted[:recommendation]
        guardrails << "Late entry: recommendation downgraded"
      end

      if low_confidence_requires_ranking_penalty?(adjusted, theme_score)
        adjusted[:ranking_score] = [adjusted[:ranking_score].to_f - LOW_CONFIDENCE_RANKING_PENALTY, 0].max
        guardrails << "Low confidence: ranking penalized unless an exceptional reason exists"
      elsif adjusted[:confidence] == "low"
        guardrails << "Low confidence tolerated because theme or score is exceptionally strong"
      end

      adjusted[:playbook_guardrails] = guardrails.uniq
      adjusted
    end

    def breakout_confirmation_missing_for_buy_now?(result, readiness)
      result[:recommendation] == "buy_now" &&
        (readiness.blank? || readiness[:breakout_score].to_f < BUY_NOW_MIN_BREAKOUT)
    end

    def downgrade_recommendation(recommendation)
      case recommendation
      when "buy_now"
        "watch"
      when "watch"
        "skip"
      else
        recommendation
      end
    end

    def low_confidence_requires_ranking_penalty?(result, theme_score)
      result[:confidence] == "low" && !exceptional_reason_for_low_confidence?(result, theme_score)
    end

    def exceptional_reason_for_low_confidence?(result, theme_score)
      theme_score.to_f >= EXCEPTIONAL_THEME_REASON_THRESHOLD ||
        (result[:deterministic_score].to_f >= EXCEPTIONAL_SCORE_REASON_THRESHOLD && result[:entry_timing] == "optimal")
    end

    def identify_missing_fields(rec, strategy_type)
      case strategy_type
      when "breakout_trade"
        missing = []
        missing << "entry_price" if rec.chartinglens_entry_price.blank?
        missing << "target" if rec.target_price.blank?
        missing << "stop" if rec.stop_loss_price.blank?
        missing << "entry_score" if rec.entry_score.blank?
        missing << "last_price" if rec.last_price.blank?
        missing
      when "dividend_compounder"
        missing = []
        missing << "last_price" if rec.last_price.blank?
        missing << "dividend_yield" if rec.dividend_yield.blank?
        missing
      else
        rec.last_price.blank? ? ["last_price"] : []
      end
    end

    def compute_metrics(rec, quote_flags:)
      current_price = quote_flags[:usable_for_analysis] ? rec.last_price : nil
      entry_price = rec.chartinglens_entry_price
      target_price = rec.target_price
      stop_price = rec.stop_loss_price
      upside_pct = percentage_change(target_price, current_price)
      downside_pct = current_price.present? && stop_price.present? ? percentage_change(current_price, stop_price) : nil
      reward_risk_ratio = if upside_pct.present? && downside_pct.present? && downside_pct.positive?
        round_decimal(upside_pct / downside_pct)
      end

      {
        paper_return_pct: round_decimal(rec.paper_return_pct),
        upside_pct: round_decimal(upside_pct),
        downside_pct: round_decimal(downside_pct),
        reward_risk_ratio: reward_risk_ratio,
        in_entry_zone: in_entry_zone?(current_price, entry_price, target_price),
        near_target: near_target?(current_price, target_price, upside_pct),
        below_stop: below_stop?(current_price, stop_price)
      }
    end

    def breakout_scorecard(rec, metrics, missing_fields, has_open_trade, theme_score)
      Signals::Scoring::BreakoutScorer.new(
        recommendation: rec,
        metrics: metrics,
        missing_fields: missing_fields,
        has_open_trade: has_open_trade,
        theme_score: theme_score,
        weights: SCORE_WEIGHTS
      ).scorecard
    end

    def trend_scorecard(missing_fields, quote_flags, trend, theme_score)
      Signals::Scoring::TrendScorer.new(
        missing_fields: missing_fields,
        quote_flags: quote_flags,
        trend: trend,
        theme_score: theme_score
      ).scorecard
    end

    def dividend_scorecard(rec, missing_fields, quote_flags, trend, theme_score)
      Signals::Scoring::DividendScorer.new(
        recommendation: rec,
        missing_fields: missing_fields,
        quote_flags: quote_flags,
        trend: trend,
        theme_score: theme_score
      ).scorecard
    end

    def trend_profile_for(rec, require_longer_history:)
      time_series = fetch_time_series(rec.symbol)
      candles = Array(time_series[:candles])
      closes = candles.filter_map { |candle| candle[:close]&.to_f }
      current_price = rec.last_price&.to_f
      minimum = require_longer_history ? 50 : 20

      unless current_price.present? && closes.size >= minimum
        return {
          score: nil,
          notes: ["Trend history is limited; recent daily candles were not available."],
          flags: [],
          above_20: false,
          above_50: false,
          higher_lows: false,
          pullback_held: false,
          moderate_volatility: false,
          erratic: false,
          trend_broken: false,
          positive_trend: false,
          extended_above_trend: false,
          time_series_source: time_series[:provider],
          time_series_unavailable_reason: time_series[:unavailable_reason]
        }
      end

      sma20 = simple_moving_average(closes, 20)
      sma50 = simple_moving_average(closes, 50)
      recent = closes.last(10)
      prior = closes.last(20).first(10)
      volatility = rolling_volatility(closes.last(20))
      higher_lows = closes.last(8).each_cons(2).count { |a, b| b >= a * 0.99 } >= 5
      recent_low = recent.min
      prior_low = prior.min
      recent_high = recent.max
      prior_high = prior.max
      pullback_held = prior_low.present? && recent_low.present? && recent_low >= prior_low * 0.98 && recent.last >= recent.first
      moderate_volatility = volatility.present? && volatility <= 0.035
      erratic = volatility.present? && volatility >= 0.06
      trend_broken = sma20.present? && current_price < sma20 * 0.97
      positive_trend = recent_high >= prior_high && recent_low >= prior_low
      extended_above_trend = (sma20.present? && current_price > sma20 * 1.08) || (sma50.present? && current_price > sma50 * 1.12)
      yield_trap = rec.dividend_yield.to_d >= 5.0 && (trend_broken || erratic || !positive_trend)

      notes = []
      flags = []

      if sma20.present? && current_price > sma20
        notes << "Price is above the 20-day average."
        flags << "Above 20-day"
      else
        notes << "Price is below the 20-day average."
      end

      if sma50.present? && current_price > sma50
        notes << "Price is above the 50-day average."
        flags << "Above 50-day"
      elsif sma50.present?
        notes << "Price is below the 50-day average."
      end

      if pullback_held
        notes << "Recent pullback held and price resumed upward."
        flags << "Pullback held"
      end

      if higher_lows
        notes << "Higher-lows structure is intact."
        flags << "Higher lows"
      end

      if moderate_volatility
        notes << "Volatility is moderate instead of chaotic."
        flags << "Moderate volatility"
      elsif erratic
        notes << "Volatility looks erratic for a compounder profile."
        flags << "Erratic"
      end

      if trend_broken
        notes << "Price is materially below medium-term trend support."
        flags << "Trend broken"
      end

      trend_score = 0
      trend_score += 15 if current_price > sma20.to_f
      trend_score += 15 if sma50.present? && current_price > sma50.to_f
      trend_score += 10 if pullback_held
      trend_score += 10 if higher_lows
      trend_score += 10 if moderate_volatility
      trend_score -= 15 if erratic
      trend_score -= 10 if trend_broken

      {
        score: trend_score.clamp(0, 60),
        notes: notes,
        flags: flags.uniq,
        above_20: sma20.present? && current_price > sma20,
        above_50: sma50.present? && current_price > sma50,
        higher_lows: higher_lows,
        pullback_held: pullback_held,
        moderate_volatility: moderate_volatility,
        erratic: erratic,
        trend_broken: trend_broken,
        positive_trend: positive_trend,
        extended_above_trend: extended_above_trend,
        yield_trap: yield_trap,
        time_series_source: time_series[:provider],
        time_series_unavailable_reason: time_series[:unavailable_reason]
      }
    end

    def compounder_metrics_for(rec, strategy_type:, trend:, theme_score:)
      {
        trend_quality_score: trend_quality_score_for(trend),
        volatility_control_score: volatility_control_score_for(trend),
        pullback_quality_score: pullback_quality_score_for(trend),
        valuation_extension_score: valuation_extension_score_for(trend),
        dividend_quality_score: dividend_quality_score_for(rec, strategy_type:, trend:),
        theme_alignment_score: theme_score
      }
    end

    def return_profile_for(rec)
      price_return_1y = rec.price_return_1y
      price_return_3y = rec.price_return_3y
      total_return_1y = rec.total_return_1y
      total_return_3y = rec.total_return_3y

      if price_return_1y.blank? || price_return_3y.blank?
        time_series = fetch_time_series(rec.symbol)
        closes = Array(time_series[:candles]).filter_map { |candle| candle[:close]&.to_f }
        current_close = closes.last || rec.last_price&.to_f
        price_return_1y ||= round_decimal(percentage_change(current_close, close_n_periods_ago(closes, 252)))
        price_return_3y ||= round_decimal(percentage_change(current_close, close_n_periods_ago(closes, 756)))
      end

      total_return_1y ||= estimated_total_return(price_return_1y, rec.dividend_yield, years: 1)
      total_return_3y ||= estimated_total_return(price_return_3y, rec.dividend_yield, years: 3)

      {
        price_return_1y: round_decimal(price_return_1y),
        price_return_3y: round_decimal(price_return_3y),
        total_return_1y: round_decimal(total_return_1y),
        total_return_3y: round_decimal(total_return_3y)
      }
    end

    def breakout_readiness_for(rec, metrics:, missing_fields:, has_open_trade:, quote_flags:)
      return empty_breakout_readiness unless breakout_readiness_candidate?(metrics, quote_flags, missing_fields, has_open_trade)

      time_series = fetch_time_series(rec.symbol)
      Signals::MomentumBreakoutAnalyzer.analyze(recommendation: rec, time_series: time_series)
    end

    def breakout_readiness_candidate?(metrics, quote_flags, missing_fields, has_open_trade)
      metrics[:reward_risk_ratio].to_f >= 1.0 &&
        quote_flags[:quote_quality] == "ok" &&
        critical_missing_fields(missing_fields).empty? &&
        !has_open_trade
    end

    def fetch_time_series(symbol)
      @time_series_cache[symbol.to_s.upcase] ||= @time_series_fetcher.fetch(symbol)
    end

    def map_breakout_recommendation(score, metrics, quote_flags, readiness, buy_now_eligible)
      return "watch" if quote_flags[:quote_quality] == "suspect"
      return "skip" if metrics[:below_stop]
      return "buy_now" if buy_now_eligible
      return "watch" if score >= BUY_NOW_MIN_SCORE
      return "watch" if breakout_candidate_without_confirmation?(score, readiness)
      return "watch" if score >= WATCH_MIN_SCORE

      "skip"
    end

    def map_breakout_confidence(score, missing_fields, has_open_trade, quote_flags, buy_now_eligible, readiness)
      return "low" if quote_flags[:quote_quality] == "suspect"
      return "low" if quote_flags[:quote_quality] == "fallback"
      return "low" if critical_missing_fields(missing_fields).any?
      return "low" if score < WATCH_MIN_SCORE
      return "high" if buy_now_eligible
      return "low" if readiness[:momentum_score].nil? && readiness[:breakout_score].nil?
      return "medium" if has_open_trade

      "medium"
    end

    def breakout_buy_now_eligible?(rec, score, metrics, missing_fields, has_open_trade, quote_flags, readiness)
      return false unless score >= BUY_NOW_MIN_SCORE
      return false if metrics[:reward_risk_ratio].blank? || metrics[:reward_risk_ratio] < BUY_NOW_MIN_REWARD_RISK
      return false unless quote_flags[:quote_quality] == "ok"
      return false if quote_flags[:fallback_used]
      return false if critical_missing_fields(missing_fields).any?
      return false if has_open_trade
      return false if readiness[:momentum_score].to_f < BUY_NOW_MIN_MOMENTUM
      return false if readiness[:breakout_score].to_f < BUY_NOW_MIN_BREAKOUT
      return false if readiness[:momentum_score].nil? || readiness[:breakout_score].nil?
      return false if rec.win_rate.present? && rec.win_rate.to_d < 50
      return false if stale_signal?(rec) && !very_strong_breakout_readiness?(readiness)
      return false if metrics[:near_target]
      return false if metrics[:downside_pct].present? && metrics[:downside_pct] < 2

      true
    end

    def compute_pre_breakout_score(rec, score, metrics, missing_fields, quote_flags, readiness)
      pre_breakout_score = 0
      pre_breakout_score += 20 if score >= 60
      pre_breakout_score += 15 if readiness[:momentum_score].to_f >= STARTER_MIN_MOMENTUM
      pre_breakout_score += 10 if readiness[:breakout_score].to_f >= STARTER_MIN_BREAKOUT
      pre_breakout_score += 10 if metrics[:reward_risk_ratio].to_f >= STARTER_MIN_REWARD_RISK
      pre_breakout_score += 10 if rec.entry_score.to_i >= STARTER_MIN_ENTRY_SCORE
      pre_breakout_score -= 15 if rec.win_rate.present? && rec.win_rate.to_d < 40
      pre_breakout_score -= 15 if metrics[:near_target]
      pre_breakout_score -= 20 unless quote_flags[:quote_quality] == "ok"
      pre_breakout_score -= 20 if metrics[:below_stop]
      pre_breakout_score -= 10 if critical_missing_fields(missing_fields).any?
      pre_breakout_score.clamp(0, 100)
    end

    def starter_candidate?(rec, metrics, missing_fields, has_open_trade, quote_flags, readiness, recommendation, buy_now_eligible, pre_breakout_score)
      return false if buy_now_eligible
      return false unless recommendation == "watch"
      return false if has_open_trade
      return false unless quote_flags[:quote_quality] == "ok"
      return false if quote_flags[:fallback_used]
      return false if rec.last_price.blank? || rec.chartinglens_entry_price.blank?
      return false if rec.stop_loss_price.blank?
      return false if critical_missing_fields(missing_fields).any?
      return false if stale_signal?(rec) && !very_strong_breakout_readiness?(readiness)
      return false if metrics[:near_target] || metrics[:below_stop]
      return false if rec.win_rate.present? && rec.win_rate.to_d < 40
      return false unless pre_breakout_score >= 45

      [
        readiness[:momentum_score].to_f >= STARTER_MIN_MOMENTUM,
        readiness[:breakout_score].to_f >= STARTER_MIN_BREAKOUT,
        metrics[:reward_risk_ratio].to_f >= STARTER_MIN_REWARD_RISK,
        rec.entry_score.to_i >= STARTER_MIN_ENTRY_SCORE
      ].count(true) >= 1 && score_like_starter_candidate?(metrics, readiness, rec)
    end

    def collect_starter_candidate_reasons(rec, metrics, missing_fields, has_open_trade, quote_flags, readiness, recommendation, buy_now_eligible, pre_breakout_score)
      reasons = []
      reasons << "Recommendation stayed on watch rather than Buy Now" if recommendation == "watch" && !buy_now_eligible
      reasons << "Deterministic score stayed strong enough for an early look" if pre_breakout_score >= 45
      reasons << "Momentum is strong for a pre-breakout setup" if readiness[:momentum_score].to_f >= STARTER_MIN_MOMENTUM
      reasons << "Breakout pressure is building even without full confirmation" if readiness[:breakout_score].to_f >= STARTER_MIN_BREAKOUT
      reasons << "Reward/risk remains favorable before full confirmation" if metrics[:reward_risk_ratio].to_f >= STARTER_MIN_REWARD_RISK
      reasons << "Entry score is strong" if rec.entry_score.to_i >= STARTER_MIN_ENTRY_SCORE
      reasons << "Quote quality is clean" if quote_flags[:quote_quality] == "ok"
      reasons << "Signal still needs confirmation before a full Buy Now" unless buy_now_eligible
      reasons -= ["Deterministic score stayed strong enough for an early look"] if has_open_trade || critical_missing_fields(missing_fields).any?
      reasons
    end

    def breakout_good_reasons(rec, metrics, score, quote_flags, readiness, buy_now_eligible, theme_score, starter_candidate_reasons:, starter_candidate:)
      reasons = []
      reasons << "Quote refresh looks clean" if quote_flags[:quote_quality] == "ok" && quote_flags[:provider].present?
      reasons << "Strong setup quality score (#{score})" if score >= BUY_NOW_MIN_SCORE
      reasons << "Strong entry score (#{rec.entry_score})" if rec.entry_score.present? && rec.entry_score >= 80
      reasons << "Healthy historical win rate (#{rec.win_rate.to_f.round(1)}%)" if rec.win_rate.present? && rec.win_rate.to_d >= 55
      reasons << "Meaningful analyst upside remains (#{rec.analyst_upside.to_f.round(1)}%)" if rec.analyst_upside.present? && rec.analyst_upside.to_d >= 20
      reasons << "Reward/risk is favorable at #{metrics[:reward_risk_ratio]}x" if metrics[:reward_risk_ratio].present? && metrics[:reward_risk_ratio] >= 2.0
      reasons << "Current price is still in the early part of the setup" if metrics[:in_entry_zone]
      reasons << "Material upside remains to the target (#{metrics[:upside_pct]}%)" if metrics[:upside_pct].present? && metrics[:upside_pct] >= 15
      reasons << "Momentum confirmation is strong (#{readiness[:momentum_score]}/40)" if readiness[:momentum_score].to_f >= BUY_NOW_MIN_MOMENTUM
      reasons << "Breakout readiness is strong (#{readiness[:breakout_score]}/40)" if readiness[:breakout_score].to_f >= BUY_NOW_MIN_BREAKOUT
      reasons << "Theme alignment adds a modest tailwind (#{theme_score})" if theme_score >= 15
      reasons << "Eligible for Buy Now because setup quality, momentum, and breakout gates all passed" if buy_now_eligible
      reasons << "Starter candidate: #{starter_candidate_reasons.join('; ')}" if starter_candidate && starter_candidate_reasons.any?
      reasons.presence || ["Setup has some constructive qualities, but the edge is not overwhelming yet"]
    end

    def breakout_bad_reasons(rec, metrics, missing_fields, has_open_trade, quote_flags, readiness, buy_now_eligible, score)
      reasons = []
      reasons << "Quote data may be unreliable" if quote_flags[:quote_quality] == "suspect"
      reasons << "Quote uses fallback data" if quote_flags[:fallback_used]
      reasons << "Missing key fields: #{missing_fields.join(', ')}" if missing_fields.any?
      reasons << "An open trade already exists for this setup" if has_open_trade
      reasons << "Price is already below the stop level" if metrics[:below_stop]
      reasons << "Price is already close to the target, leaving less room for upside" if metrics[:near_target]
      reasons << "Historical win rate is weak (#{rec.win_rate.to_f.round(1)}%)" if rec.win_rate.present? && rec.win_rate.to_d < 45
      reasons << "Analyst upside is limited (#{rec.analyst_upside.to_f.round(1)}%)" if rec.analyst_upside.present? && rec.analyst_upside.to_d < 10
      reasons << "Paper return is already down #{metrics[:paper_return_pct]}%" if metrics[:paper_return_pct].present? && metrics[:paper_return_pct] <= -5
      reasons << "Momentum confirmation is still missing" if readiness[:momentum_score].present? && readiness[:momentum_score] < BUY_NOW_MIN_MOMENTUM
      reasons << "Breakout has not triggered yet" if readiness[:breakout_score].present? && readiness[:breakout_score] < BUY_NOW_MIN_BREAKOUT
      reasons << "Momentum data is unavailable, so Buy Now confidence stays capped" if readiness[:momentum_score].nil?
      reasons << "Signal is stale and needs exceptional strength to justify immediate action" if stale_signal?(rec) && !very_strong_breakout_readiness?(readiness)
      reasons << "Current price is too close to the stop for a Buy Now classification" if metrics[:downside_pct].present? && metrics[:downside_pct] < 2
      reasons << "Current price is too close to the target to justify a fresh Buy Now" if metrics[:near_target]
      reasons << "Buy Now gates did not fully pass, so the setup stays on watch" if !buy_now_eligible && breakout_score_like_candidate?(score)
      reasons.presence || ["No major risk stood out from the available data"]
    end

    def breakout_watch_items(rec, metrics, missing_fields, readiness, buy_now_eligible, quote_flags, starter_candidate:)
      watches = []
      watches << "Needs quote verification before acting" if quote_flags[:quote_quality] == "suspect"

      if rec.resistance_price.present? && rec.last_price.present? && rec.resistance_price > rec.last_price
        watches << "Watch for a clean move above resistance at $#{rec.resistance_price}"
      end

      if rec.support_price.present? && rec.last_price.present? && rec.support_price < rec.last_price
        watches << "Watch whether support near $#{rec.support_price} holds on any pullback"
      end

      if metrics[:downside_pct].present?
        watches << "Reassess quickly if price moves toward the stop; downside room is #{metrics[:downside_pct]}%"
      elsif rec.stop_loss_price.present?
        watches << "Confirm the stop at $#{rec.stop_loss_price} still makes sense with a fresh price update"
      end

      if missing_fields.include?("last_price") || rec.latest_price_at.blank? || rec.latest_price_at.to_date < Date.current
        watches << "Needs fresh price snapshot update"
      end

      watches << "Wait for momentum confirmation to improve before considering Buy Now" if readiness[:momentum_score].present? && readiness[:momentum_score] < BUY_NOW_MIN_MOMENTUM
      watches << "Watch for a cleaner breakout trigger before upgrading from Watch" if readiness[:breakout_score].present? && readiness[:breakout_score] < BUY_NOW_MIN_BREAKOUT
      watches << "Re-run analysis once more price history is available for momentum checks" if readiness[:momentum_score].nil?
      watches << "Monitor progress toward the target near $#{rec.target_price}" if rec.target_price.present?
      watches << "Signal has been active for #{rec.held_days} days; make sure the thesis is still fresh" if rec.held_days.present? && rec.held_days > 7
      watches << "Setup is fully eligible now; keep execution disciplined and confirm the thesis remains intact" if buy_now_eligible
      watches << "Starter candidate only: treat any entry as partial until breakout confirmation improves" if starter_candidate

      watches.uniq.presence || ["Watch for a fresh price update before acting on the setup"]
    end

    def breakout_summary(recommendation, score, missing_fields, has_open_trade, readiness, starter_candidate:, pre_breakout_score:)
      uncertainty_note = []
      uncertainty_note << "data is incomplete" if missing_fields.any?
      uncertainty_note << "an open trade already exists" if has_open_trade

      case recommendation
      when "buy_now"
        "Eligible for Buy Now because setup quality, momentum, and breakout confirmation all passed conservatively."
      when "watch"
        if starter_candidate
          "Starter Candidate: strong setup quality and momentum are present, but breakout confirmation is not fully there yet. Pre-breakout score is #{pre_breakout_score}."
        elsif readiness[:momentum_score].to_f < BUY_NOW_MIN_MOMENTUM
          "Strong setup, but momentum confirmation is still missing. Deterministic score is #{score}."
        elsif readiness[:breakout_score].to_f < BUY_NOW_MIN_BREAKOUT
          "Good reward/risk, but breakout has not triggered. Deterministic score is #{score}."
        else
          "Worth watching for confirmation. Deterministic score is #{score}#{uncertainty_note.any? ? " and #{uncertainty_note.join(' while ')}" : ''}."
        end
      else
        "Pass for now. Deterministic score is #{score} and the current setup looks too fragile or incomplete for action."
      end
    end

    def display_recommendation(strategy_type, recommendation)
      case strategy_type
      when "trend_compounder", "theme_watchlist"
        recommendation == "skip" ? "avoid" : (recommendation == "watch" ? "accumulate" : "accumulate")
      when "dividend_compounder"
        recommendation == "buy_now" ? "strong_compounder" : (recommendation == "watch" ? "watch" : "avoid")
      else
        recommendation
      end
    end

    def critical_missing_fields(missing_fields)
      missing_fields & %w[entry_price target stop last_price]
    end

    def percentage_change(high_value, low_value)
      return nil if high_value.blank? || low_value.blank? || low_value.to_d.zero?

      ((high_value.to_d - low_value.to_d) / low_value.to_d) * 100
    end

    def in_entry_zone?(current_price, entry_price, target_price)
      return false if current_price.blank? || entry_price.blank? || target_price.blank?

      midpoint = entry_price.to_d + ((target_price.to_d - entry_price.to_d) / 2)
      current_price.to_d >= entry_price.to_d && current_price.to_d <= midpoint
    end

    def near_target?(current_price, target_price, upside_pct)
      return false if current_price.blank? || target_price.blank?

      upside_pct.present? ? upside_pct <= 5 : current_price.to_d >= (target_price.to_d * 0.95)
    end

    def below_stop?(current_price, stop_price)
      current_price.present? && stop_price.present? && current_price.to_d <= stop_price.to_d
    end

    def quote_flags_for(rec)
      symbol_flags = @quote_quality_summary.dig(:per_symbol, rec.symbol.to_s.upcase) || {}
      quote_quality = symbol_flags[:status].presence || symbol_flags[:quote_quality].presence || inferred_quote_quality_for(rec)
      usable_for_analysis = rec.last_price.present? && !quote_quality.in?(%w[missing suspect])

      {
        quote_quality: quote_quality,
        provider: symbol_flags[:provider],
        fallback_used: symbol_flags[:fallback_used] || quote_quality.in?(%w[fallback stale]),
        warnings: Array(symbol_flags[:warnings]),
        # Suspect quotes are visible and explainable, but they should not drive
        # timing-sensitive math like near-target or below-stop checks.
        usable_for_analysis: usable_for_analysis,
        usable_for_timing: quote_quality == "ok",
        price_data_available: rec.last_price.present? && !quote_quality.in?(%w[missing suspect]),
        timing_reliable: quote_quality == "ok"
      }
    end

    def inferred_quote_quality_for(rec)
      return "missing" if rec.last_price.blank?
      return "stale" if rec.latest_price_at.blank? || rec.latest_price_at < 1.day.ago

      "ok"
    end

    def stale_signal?(rec)
      recommendation_age = rec.recommendation_date.present? ? (Date.current - rec.recommendation_date).to_i : 0
      rec.held_days.to_i > STALE_SIGNAL_DAYS || recommendation_age > STALE_SIGNAL_DAYS
    end

    def very_strong_breakout_readiness?(readiness)
      readiness[:momentum_score].to_f >= 30 && readiness[:breakout_score].to_f >= 25
    end

    def breakout_score_like_candidate?(score)
      score >= BUY_NOW_MIN_SCORE || score >= WATCH_MIN_SCORE
    end

    def score_like_starter_candidate?(metrics, readiness, rec)
      readiness[:momentum_score].to_f >= STARTER_MIN_MOMENTUM ||
        readiness[:breakout_score].to_f >= STARTER_MIN_BREAKOUT ||
        metrics[:reward_risk_ratio].to_f >= STARTER_MIN_REWARD_RISK ||
        rec.entry_score.to_i >= STARTER_MIN_ENTRY_SCORE
    end

    def breakout_candidate_without_confirmation?(score, readiness)
      score >= WATCH_MIN_SCORE || readiness[:momentum_score].to_f >= 15 || readiness[:breakout_score].to_f >= 15
    end

    def breakout_entry_timing(metrics, readiness, starter_candidate, buy_now_eligible)
      return "late" if metrics[:near_target]
      return "early" if starter_candidate || readiness[:breakout_score].to_f < BUY_NOW_MIN_BREAKOUT
      return "optimal" if buy_now_eligible && !metrics[:near_target] && !metrics[:below_stop]

      "optimal"
    end

    def simple_moving_average(closes, period)
      return if closes.size < period

      closes.last(period).sum / period.to_f
    end

    def rolling_volatility(closes)
      return if closes.size < 2

      returns = closes.each_cons(2).map { |previous, current| ((current - previous) / previous).abs }
      returns.sum / returns.size
    end

    def trend_quality_score_for(trend)
      score = 0
      score += 10 if trend[:above_20]
      score += 10 if trend[:above_50]
      score += 5 if trend[:higher_lows]
      score += 5 if trend[:positive_trend]
      round_decimal(score)
    end

    def volatility_control_score_for(trend)
      score = 0
      score += 10 if trend[:moderate_volatility]
      score += 5 unless trend[:erratic]
      score -= 10 if trend[:erratic]
      round_decimal(score.clamp(0, 15))
    end

    def pullback_quality_score_for(trend)
      score = 0
      score += 15 if trend[:pullback_held]
      score += 5 if trend[:higher_lows]
      round_decimal(score.clamp(0, 20))
    end

    def valuation_extension_score_for(trend)
      score = 0
      score += 10 unless trend[:extended_above_trend]
      score += 5 if trend[:pullback_held]
      score -= 10 if trend[:extended_above_trend]
      round_decimal(score.clamp(0, 15))
    end

    def dividend_quality_score_for(rec, strategy_type:, trend:)
      return nil unless strategy_type == "dividend_compounder"

      score = 0
      score += 10 if rec.dividend_yield.to_d >= 2.0
      score += 10 if rec.dividend_growth_years.to_i >= 10
      score += 5 if rec.dividend_growth_rate.to_d >= 5.0
      score += 5 if rec.payout_ratio.present? && rec.payout_ratio.to_d <= 70
      score -= 10 if trend[:yield_trap]
      round_decimal(score.clamp(0, 30))
    end

    def close_n_periods_ago(closes, periods)
      return if closes.size < periods

      closes[-periods]
    end

    def estimated_total_return(price_return, dividend_yield, years:)
      return round_decimal(price_return) if price_return.present? && dividend_yield.blank?
      return nil if price_return.blank?

      round_decimal(price_return.to_f + (dividend_yield.to_f * years.to_i))
    end

    def round_decimal(value)
      value&.round(2)&.to_f
    end

    def decimal_or_nil(value)
      value&.to_f
    end

    def empty_breakout_readiness
      {
        momentum_score: nil,
        breakout_score: nil,
        momentum_notes: [],
        breakout_notes: [],
        momentum_flags: [],
        breakout_flags: [],
        time_series_source: nil,
        time_series_unavailable_reason: nil
      }
    end
  end
end
