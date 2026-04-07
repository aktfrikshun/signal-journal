class SignalAnalysisController < ApplicationController
  MISSING_PRICE_WARNING_THRESHOLD = 0.20

  def today
    @todays_signals = todays_signals_scope.includes(:price_snapshots, :trade)
    @todays_analyses = SignalAnalysis.for_date(Date.current).includes(:signal_recommendation).order(ranking_score: :desc)
    @has_recent_analysis = @todays_analyses.any?
    @analysis_run_at = @todays_analyses.maximum(:updated_at)
    @latest_price_update_at = @todays_signals.maximum(:latest_price_at)
    @stale_analysis_count = stale_analysis_count(@todays_signals, @todays_analyses)
    @analysis_stale = @stale_analysis_count.positive?
    @analysis_counts = @todays_analyses.group_by(&:recommendation).transform_values(&:count)
    @starter_candidate_count = @todays_analyses.count(&:starter_candidate?)
    @current_quote_quality_summary = quote_quality_summary_for_existing_prices(@todays_signals)
    @quote_quality_banner = build_quote_quality_banner(@current_quote_quality_summary, analysis_stale: @analysis_stale)
    @quote_source_summary = build_quote_source_summary(@todays_signals)
    @stale_signal_count = stale_signal_count(@todays_signals)
    @strategy_counts = @todays_signals.unscope(:order).group(:strategy_type).count
    @theme_counts = @todays_signals.unscope(:order).group(:theme).count
  end

  def run_today
    todays_signals = todays_signals_scope.includes(:trade, :price_snapshots)

    if todays_signals.empty?
      flash[:warning] = "No signals imported for today yet."
      redirect_to today_signal_analysis_path
      return
    end

    quote_quality_summary = quote_quality_summary_for_existing_prices(todays_signals)

    warning_message = missing_price_warning_for(todays_signals)
    quote_warning_message = quote_quality_warning_message(quote_quality_summary)
    analyzed_signals = Signals::RecommendationAnalyzer.analyze(
      recommendations: todays_signals,
      quote_quality_summary: quote_quality_summary
    )
    analyzed_signals = Ai::SignalReviewService.review(signals: analyzed_signals)
    persist_results!(analyzed_signals)

    ai_used = analyzed_signals.any? { |analysis| analysis[:source] == "rules+ai" }
    flash[:success] = success_message_for(
      count: todays_signals.size,
      ai_used: ai_used,
      latest_price_update_at: todays_signals.maximum(:latest_price_at)
    )
    flash[:warning] = [warning_message, quote_warning_message].compact.join(" ") if warning_message.present? || quote_warning_message.present?
    redirect_to today_signal_analysis_path
  end

  def chloe_brief
    @todays_analyses = filtered_brief_scope
    @brief_title = brief_title
    @brief_builder = Signals::ChloeBriefBuilder.new(
      analyses: @todays_analyses,
      title: @brief_title,
      prompt_focus: brief_prompt_focus
    )
    @brief_text = @brief_builder.to_text
    @brief_preview = @brief_builder.preview_rows
    @brief_summary = @brief_builder.summary
    @brief_intelligence = @brief_builder.structured_payload
    @excluded_summary = @brief_builder.excluded_summary
  end

  private

  def todays_signals_scope
    SignalRecommendation
      .for_recommendation_date(Date.current)
      .order(:symbol)
  end

  def filtered_brief_scope
    scope = SignalAnalysis.for_date(Date.current).includes(:signal_recommendation).order(ranking_score: :desc)
    scope = scope.where(theme: params[:theme]) if params[:theme].present?
    scope = scope.by_strategy_group(params[:strategy_group]) if params[:strategy_group].present?

    case params[:brief]
    when "today_breakout"
      scope.where(strategy_type: [nil, "breakout_trade"])
    when "compounders"
      scope.where(strategy_type: %w[trend_compounder dividend_compounder])
    when "dividend_power_demand"
      scope.where(strategy_type: "dividend_compounder", theme: "power_demand")
    else
      scope
    end
  end

  def brief_title
    return "#{params[:theme].to_s.humanize} Theme Chloe Brief" if params[:theme].present?

    case params[:brief]
    when "today_breakout"
      "Today's Breakout Chloe Brief"
    when "compounders"
      "Compounder Chloe Brief"
    when "dividend_power_demand"
      "Dividend + Power Demand Chloe Brief"
    else
      "Today's Breakout Chloe Brief"
    end
  end

  def brief_prompt_focus
    return "Rank the most compelling names in this theme, explain which fit the theme cleanly, and separate durable compounders from speculative watchlist names." if params[:theme].present?

    case params[:brief]
    when "compounders"
      "Rank the best compounders to accumulate, explain trend durability, and flag which names are watch-only versus strong long-term candidates."
    when "dividend_power_demand"
      "Rank the strongest dividend names tied to power demand, explain payout durability plus theme fit, and identify which names look most resilient."
    else
      "Please rank the best candidates for action, explain why each is attractive or risky, and separate watch-only names from any potential action candidates."
    end
  end

  def persist_results!(analyzed_signals)
    SignalAnalysis.transaction do
      SignalAnalysis.for_date(Date.current).where(signal_recommendation_id: analyzed_signals.map { |row| row[:signal_recommendation_id] }).delete_all

      analyzed_signals.each do |analysis_data|
        recommendation = SignalRecommendation.find(analysis_data[:signal_recommendation_id])
        recommendation.update!(
          breakout_trade_score: analysis_data[:breakout_score]&.round,
          compounder_score: analysis_data[:compounder_score]&.round,
          theme_alignment_score: analysis_data[:theme_alignment_score]&.round
        )

        SignalAnalysis.create!(
          signal_recommendation_id: analysis_data[:signal_recommendation_id],
          analysis_date: Date.current,
          source: analysis_data[:source] || "rules",
          strategy_type: analysis_data[:strategy_type],
          theme: analysis_data[:theme],
          ai_model_name: analysis_data[:ai_model_name],
          recommendation: analysis_data[:recommendation],
          confidence: analysis_data[:confidence],
          deterministic_score: analysis_data[:deterministic_score],
          ranking_score: analysis_data[:ranking_score] || analysis_data[:deterministic_score],
          momentum_score: analysis_data[:momentum_score],
          breakout_score: analysis_data[:breakout_score],
          pre_breakout_score: analysis_data[:pre_breakout_score],
          compounder_score: analysis_data[:compounder_score],
          theme_alignment_score: analysis_data[:theme_alignment_score],
          buy_now_eligible: analysis_data[:buy_now_eligible] || false,
          starter_candidate: analysis_data[:starter_candidate] || false,
          starter_candidate_reasons: serialize_text_list(analysis_data[:starter_candidate_reasons]),
          entry_timing: analysis_data[:entry_timing],
          analysis_stage: analysis_data[:analysis_stage],
          reward_risk_ratio: analysis_data[:reward_risk_ratio],
          paper_return_pct: analysis_data[:paper_return_pct],
          summary: analysis_data[:summary],
          good_reasons: serialize_text_list(analysis_data[:good_reasons]),
          bad_reasons: serialize_text_list(analysis_data[:bad_reasons]),
          momentum_notes: serialize_text_list(analysis_data[:momentum_notes]),
          breakout_notes: serialize_text_list(analysis_data[:breakout_notes]),
          what_to_watch: serialize_text_list(analysis_data[:what_to_watch]),
          raw_response: analysis_data[:raw_response],
          metadata: analysis_data[:metadata].to_json
        )
      end
    end
  end

  def serialize_text_list(value)
    Array(value).reject(&:blank?).to_json
  end

  def missing_price_warning_for(signals)
    return if signals.empty?

    missing_count = signals.count { |signal| signal.last_price.blank? }
    missing_ratio = missing_count.to_f / signals.size
    return unless missing_ratio > MISSING_PRICE_WARNING_THRESHOLD

    "Analysis may be incomplete due to missing price data (#{missing_count}/#{signals.size} signals missing prices)."
  end

  def success_message_for(count:, ai_used:, latest_price_update_at:)
    analysis_message = +"Analyzed #{count} signal#{'s' unless count == 1}"
    analysis_message << (ai_used ? " with optional AI enrichment." : " using deterministic rules.")
    analysis_message << " Based on current stored prices"
    analysis_message << " as of #{latest_price_update_at.in_time_zone.strftime('%b %-d, %Y %-I:%M %p')}." if latest_price_update_at.present?
    analysis_message
  end

  def quote_quality_summary_for_existing_prices(signals)
    quote_results = signals.map do |signal|
      # Use the most recently fetched snapshot, not the market timestamp, so
      # fresh real quotes replace older fallback metadata correctly.
      latest_snapshot = signal.price_snapshots.max_by(&:created_at)
      {
        symbol: signal.symbol,
        price: signal.last_price,
        provider: latest_snapshot&.provider,
        fallback_used: latest_snapshot&.fallback_used || false,
        quote_quality: latest_snapshot&.quote_quality || inferred_quote_quality(signal),
        as_of: signal.latest_price_at,
        warnings: []
      }
    end

    MarketData::QuoteQualityChecker.check(recommendations: signals, quote_results: quote_results).tap do |summary|
      if stale_signal_count(signals).positive?
        summary[:status] = "warning" if summary[:status] == "ok"
        summary[:warnings] << "#{stale_signal_count(signals)} today's signals still need a fresh price update."
      end
    end
  end

  def quote_quality_warning_message(summary)
    return if summary[:status] == "ok"

    "Analysis completed, but quote refresh appears suspicious: #{summary[:warnings].join(' ')} Treat results cautiously."
  end

  def build_quote_quality_banner(summary, analysis_stale:)
    warnings = Array(summary[:warnings]).uniq
    status = summary[:status].presence || "ok"
    return if warnings.empty? && !analysis_stale && status == "ok"

    {
      status: status == "suspect" ? "suspect" : "warning",
      warnings: warnings.presence || ["Quote data may be unreliable. Treat analysis cautiously."]
    }
  end

  def build_quote_source_summary(signals)
    return if signals.empty?

    quote_rows = signals.map do |signal|
      snapshot = signal.price_snapshots.max_by(&:created_at)
      {
        provider: snapshot&.provider.presence || "unknown",
        fallback_used: snapshot&.fallback_used == true
      }
    end

    provider_counts = quote_rows.each_with_object(Hash.new(0)) do |row, memo|
      provider = row[:provider]
      memo[provider] += 1
    end

    total = quote_rows.size
    fallback_count = quote_rows.count { |row| row[:fallback_used] }
    real_count = quote_rows.count do |row|
      provider = row[:provider].to_s
      row[:fallback_used] != true && provider.present? && provider != "stub" && provider != "unknown"
    end

    {
      total: total,
      real_count: real_count,
      fallback_count: fallback_count,
      stub_count: provider_counts.fetch("stub", 0),
      provider_counts: provider_counts.sort.to_h,
      real_pct: percentage_of(real_count, total),
      fallback_pct: percentage_of(fallback_count, total)
    }
  end

  def percentage_of(count, total)
    return 0 if total.to_i <= 0

    ((count.to_f / total) * 100).round
  end

  def stale_signal_count(signals)
    signals.count { |signal| stale_signal?(signal) }
  end

  def stale_analysis_count(signals, analyses)
    return 0 if analyses.empty?

    analysis_by_signal_id = analyses.index_by(&:signal_recommendation_id)
    signals.count do |signal|
      analysis = analysis_by_signal_id[signal.id]
      analysis.blank? || signal.latest_price_at.present? && analysis.updated_at.present? && signal.latest_price_at > analysis.updated_at
    end
  end

  def inferred_quote_quality(signal)
    return "fallback" if latest_snapshot_uses_fallback?(signal)
    return "warning" if signal.latest_price_at.blank? || signal.latest_price_at.to_date < Date.current

    "ok"
  end

  def stale_signal?(signal)
    signal.latest_price_at.blank? ||
      signal.latest_price_at.to_date < Date.current ||
      latest_snapshot_uses_fallback?(signal)
  end

  def latest_snapshot_uses_fallback?(signal)
    snapshot = signal.price_snapshots.max_by(&:created_at)
    snapshot&.fallback_used ||
      snapshot&.provider.to_s == "stub" ||
      snapshot&.quote_quality.to_s == "fallback"
  end
end
