module Signals
  class RecommendationAnalyzer
    BUY_NOW_MIN_SCORE = 70
    WATCH_MIN_SCORE = 45
    BUY_NOW_MIN_REWARD_RISK = 2.0
    BUY_NOW_MIN_MOMENTUM = 20
    BUY_NOW_MIN_BREAKOUT = 20
    STALE_SIGNAL_DAYS = 14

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
      missing_fields = identify_missing_fields(rec)
      has_open_trade = rec.trade&.state_open? || false
      quote_flags = quote_flags_for(rec)
      metrics = compute_metrics(rec, quote_flags: quote_flags)
      score = compute_score(rec, metrics, missing_fields, has_open_trade)
      readiness = readiness_for(rec, score, metrics, missing_fields, has_open_trade, quote_flags)
      buy_now_eligible = buy_now_eligible?(rec, score, metrics, missing_fields, has_open_trade, quote_flags, readiness)
      recommendation = map_recommendation(score, missing_fields, has_open_trade, metrics, quote_flags, readiness, buy_now_eligible)
      confidence = map_confidence(score, missing_fields, has_open_trade, quote_flags, buy_now_eligible, readiness)
      good_reasons = collect_good_reasons(rec, metrics, score, quote_flags, readiness, buy_now_eligible)
      bad_reasons = collect_bad_reasons(rec, metrics, missing_fields, has_open_trade, quote_flags, readiness, buy_now_eligible, score)
      what_to_watch = collect_what_to_watch(rec, metrics, missing_fields, quote_flags, readiness, buy_now_eligible)

      {
        signal_recommendation_id: rec.id,
        symbol: rec.symbol,
        recommendation_date: rec.recommendation_date,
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
        recommendation: recommendation,
        confidence: confidence,
        deterministic_score: score,
        ranking_score: score,
        momentum_score: readiness[:momentum_score],
        breakout_score: readiness[:breakout_score],
        buy_now_eligible: buy_now_eligible,
        reward_risk_ratio: metrics[:reward_risk_ratio],
        paper_return_pct: metrics[:paper_return_pct],
        upside_pct: metrics[:upside_pct],
        downside_pct: metrics[:downside_pct],
        summary: generate_summary(recommendation, score, metrics, missing_fields, has_open_trade, readiness),
        good_reasons: good_reasons,
        bad_reasons: bad_reasons,
        what_to_watch: what_to_watch,
        momentum_notes: readiness[:momentum_notes],
        breakout_notes: readiness[:breakout_notes],
        source: "rules",
        has_open_trade: has_open_trade,
        missing_fields: missing_fields,
        metadata: {
          upside_pct: metrics[:upside_pct],
          downside_pct: metrics[:downside_pct],
          in_entry_zone: metrics[:in_entry_zone],
          near_target: metrics[:near_target],
          below_stop: metrics[:below_stop],
          has_open_trade: has_open_trade,
          missing_fields: missing_fields,
          quote_quality: quote_flags[:quote_quality],
          quote_provider: quote_flags[:provider],
          quote_fallback_used: quote_flags[:fallback_used],
          quote_warnings: quote_flags[:warnings],
          momentum_flags: readiness[:momentum_flags],
          breakout_flags: readiness[:breakout_flags],
          time_series_source: readiness[:time_series_source],
          time_series_unavailable_reason: readiness[:time_series_unavailable_reason],
          buy_now_eligible: buy_now_eligible,
          batch_quote_status: @quote_quality_summary[:status],
          batch_quote_warnings: @quote_quality_summary[:warnings]
        }
      }
    end

    def identify_missing_fields(rec)
      missing = []
      missing << "entry_price" if rec.chartinglens_entry_price.blank?
      missing << "target" if rec.target_price.blank?
      missing << "stop" if rec.stop_loss_price.blank?
      missing << "entry_score" if rec.entry_score.blank?
      missing << "last_price" if rec.last_price.blank?
      missing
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

    def percentage_change(high_value, low_value)
      return nil if high_value.blank? || low_value.blank? || low_value.to_d.zero?
      ((high_value.to_d - low_value.to_d) / low_value.to_d) * 100
    end

    def compute_score(rec, metrics, missing_fields, has_open_trade)
      score = 0
      score += SCORE_WEIGHTS[:strong_entry_score] if rec.entry_score.to_i >= 80
      score += 10 if rec.entry_score.to_i.between?(70, 79)
      score -= 5 if rec.entry_score.present? && rec.entry_score.to_i < 60

      score += SCORE_WEIGHTS[:good_win_rate] if rec.win_rate.to_d >= 55
      score += 8 if rec.win_rate.to_d.between?(45, 54.999)
      score -= 8 if rec.win_rate.present? && rec.win_rate.to_d < 45

      score += SCORE_WEIGHTS[:strong_analyst_upside] if rec.analyst_upside.to_d >= 20
      score += 8 if rec.analyst_upside.to_d.between?(10, 19.999)
      score -= 5 if rec.analyst_upside.present? && rec.analyst_upside.to_d < 10

      if metrics[:reward_risk_ratio].present?
        score += SCORE_WEIGHTS[:favorable_reward_risk] if metrics[:reward_risk_ratio] >= 2.0
        score += 10 if metrics[:reward_risk_ratio].between?(1.5, 1.99)
        score += 5 if metrics[:reward_risk_ratio].between?(1.0, 1.49)
        score -= 10 if metrics[:reward_risk_ratio] < 1.0
      end

      score += SCORE_WEIGHTS[:good_entry_zone] if metrics[:in_entry_zone]
      score += 5 if metrics[:upside_pct].present? && metrics[:upside_pct] >= 15
      score += SCORE_WEIGHTS[:near_target_penalty] if metrics[:near_target]
      score += SCORE_WEIGHTS[:missing_fields_penalty] if critical_missing_fields(missing_fields).any?
      score += SCORE_WEIGHTS[:open_trade_penalty] if has_open_trade
      score += SCORE_WEIGHTS[:invalidated_penalty] if metrics[:below_stop]

      score.clamp(0, 100)
    end

    def critical_missing_fields(missing_fields)
      missing_fields & %w[entry_price target stop last_price]
    end

    def map_recommendation(score, missing_fields, has_open_trade, metrics, quote_flags, readiness, buy_now_eligible)
      return "watch" if quote_flags[:quote_quality] == "suspect"
      return "skip" if metrics[:below_stop]
      return "buy_now" if buy_now_eligible
      return "watch" if score >= BUY_NOW_MIN_SCORE
      return "watch" if decent_setup_without_confirmation?(score, readiness)
      return "watch" if score >= WATCH_MIN_SCORE

      "skip"
    end

    def map_confidence(score, missing_fields, has_open_trade, quote_flags, buy_now_eligible, readiness)
      return "low" if quote_flags[:quote_quality] == "suspect"
      return "low" if quote_flags[:quote_quality] == "fallback"
      return "low" if critical_missing_fields(missing_fields).any?
      return "low" if score < 45
      return "high" if buy_now_eligible
      return "low" if readiness[:momentum_score].nil? && readiness[:breakout_score].nil?
      return "medium" if has_open_trade

      "medium"
    end

    def collect_good_reasons(rec, metrics, score, quote_flags, readiness, buy_now_eligible)
      reasons = []
      reasons << "Quote refresh looks clean" if quote_flags[:quote_quality] == "ok" && quote_flags[:provider].present?
      reasons << "Strong setup quality score (#{score})" if score >= BUY_NOW_MIN_SCORE
      reasons << "Strong entry score (#{rec.entry_score})" if rec.entry_score.present? && rec.entry_score >= 80
      reasons << "Healthy historical win rate (#{rec.win_rate.to_f.round(1)}%)" if rec.win_rate.present? && rec.win_rate.to_d >= 55
      reasons << "Meaningful analyst upside remains (#{rec.analyst_upside.to_f.round(1)}%)" if rec.analyst_upside.present? && rec.analyst_upside.to_d >= 20

      if metrics[:reward_risk_ratio].present? && metrics[:reward_risk_ratio] >= 2.0
        reasons << "Reward/risk is favorable at #{metrics[:reward_risk_ratio]}x"
      end

      reasons << "Current price is still in the early part of the setup" if metrics[:in_entry_zone]
      reasons << "Material upside remains to the target (#{metrics[:upside_pct]}%)" if metrics[:upside_pct].present? && metrics[:upside_pct] >= 15
      reasons << "Momentum confirmation is strong (#{readiness[:momentum_score]}/40)" if readiness[:momentum_score].to_f >= BUY_NOW_MIN_MOMENTUM
      reasons << "Breakout readiness is strong (#{readiness[:breakout_score]}/40)" if readiness[:breakout_score].to_f >= BUY_NOW_MIN_BREAKOUT
      reasons << "Eligible for Buy Now because setup quality, momentum, and breakout gates all passed" if buy_now_eligible
      reasons.presence || ["Setup has some constructive qualities, but the edge is not overwhelming yet"]
    end

    def collect_bad_reasons(rec, metrics, missing_fields, has_open_trade, quote_flags, readiness, buy_now_eligible, score)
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
      reasons << "Signal is stale and needs exceptional strength to justify immediate action" if stale_signal?(rec) && !very_strong_readiness?(readiness)
      reasons << "Current price is too close to the stop for a Buy Now classification" if metrics[:downside_pct].present? && metrics[:downside_pct] < 2
      reasons << "Current price is too close to the target to justify a fresh Buy Now" if metrics[:near_target]
      reasons << "Buy Now gates did not fully pass, so the setup stays on watch" if !buy_now_eligible && score_like_candidate?(score)
      reasons.presence || ["No major risk stood out from the available data"]
    end

    def collect_what_to_watch(rec, metrics, missing_fields, quote_flags, readiness, buy_now_eligible)
      watches = []
      watches << "Needs quote verification before acting" if quote_flags[:quote_quality] == "suspect"

      if rec.resistance_price.present? && rec.last_price.present?
        watches << "Watch for a clean move above resistance at $#{rec.resistance_price}" if rec.resistance_price > rec.last_price
      end

      if rec.support_price.present? && rec.last_price.present?
        watches << "Watch whether support near $#{rec.support_price} holds on any pullback" if rec.support_price < rec.last_price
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

      watches.uniq.presence || ["Watch for a fresh price update before acting on the setup"]
    end

    def generate_summary(recommendation, score, metrics, missing_fields, has_open_trade, readiness = nil)
      uncertainty_note = []
      uncertainty_note << "data is incomplete" if missing_fields.any?
      uncertainty_note << "an open trade already exists" if has_open_trade

      case recommendation
      when "buy_now"
        "Eligible for Buy Now because setup quality, momentum, and breakout confirmation all passed conservatively."
      when "watch"
        if readiness.present? && readiness[:momentum_score].to_f < BUY_NOW_MIN_MOMENTUM
          "Strong setup, but momentum confirmation is still missing. Deterministic score is #{score}."
        elsif readiness.present? && readiness[:breakout_score].to_f < BUY_NOW_MIN_BREAKOUT
          "Good reward/risk, but breakout has not triggered. Deterministic score is #{score}."
        else
          "Worth watching for confirmation. Deterministic score is #{score}#{uncertainty_note.any? ? " and #{uncertainty_note.join(' while ')}" : ''}."
        end
      when "skip"
        "Pass for now. Deterministic score is #{score} and the current setup looks too fragile or incomplete for action."
      else
        "See analysis details for recommendation."
      end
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

    def round_decimal(value)
      value&.round(2)&.to_f
    end

    def decimal_or_nil(value)
      value&.to_f
    end

    def quote_flags_for(rec)
      symbol_flags = @quote_quality_summary.dig(:per_symbol, rec.symbol.to_s.upcase) || {}
      {
        quote_quality: symbol_flags[:status].presence || symbol_flags[:quote_quality].presence || "ok",
        provider: symbol_flags[:provider],
        fallback_used: symbol_flags[:fallback_used] || false,
        warnings: Array(symbol_flags[:warnings]),
        usable_for_analysis: (symbol_flags[:status].presence || symbol_flags[:quote_quality].presence || "ok") != "suspect"
      }
    end

    def readiness_for(rec, score, metrics, missing_fields, has_open_trade, quote_flags)
      return empty_readiness unless readiness_candidate?(score, quote_flags, missing_fields, has_open_trade)

      time_series = fetch_time_series(rec.symbol)
      Signals::MomentumBreakoutAnalyzer.analyze(recommendation: rec, time_series: time_series)
    end

    def fetch_time_series(symbol)
      @time_series_cache[symbol.to_s.upcase] ||= @time_series_fetcher.fetch(symbol)
    end

    def readiness_candidate?(score, quote_flags, missing_fields, has_open_trade)
      score >= WATCH_MIN_SCORE &&
        quote_flags[:quote_quality] == "ok" &&
        critical_missing_fields(missing_fields).empty? &&
        !has_open_trade
    end

    def buy_now_eligible?(rec, score, metrics, missing_fields, has_open_trade, quote_flags, readiness)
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
      return false if stale_signal?(rec) && !very_strong_readiness?(readiness)
      return false if metrics[:near_target]
      return false if metrics[:downside_pct].present? && metrics[:downside_pct] < 2

      true
    end

    def stale_signal?(rec)
      recommendation_age = rec.recommendation_date.present? ? (Date.current - rec.recommendation_date).to_i : 0
      rec.held_days.to_i > STALE_SIGNAL_DAYS || recommendation_age > STALE_SIGNAL_DAYS
    end

    def very_strong_readiness?(readiness)
      readiness[:momentum_score].to_f >= 30 && readiness[:breakout_score].to_f >= 25
    end

    def score_like_candidate?(score)
      score >= BUY_NOW_MIN_SCORE || score >= WATCH_MIN_SCORE
    end

    def decent_setup_without_confirmation?(score, readiness)
      score >= WATCH_MIN_SCORE || readiness[:momentum_score].to_f >= 15 || readiness[:breakout_score].to_f >= 15
    end

    def empty_readiness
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
