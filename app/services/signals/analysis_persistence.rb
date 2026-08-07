module Signals
  class AnalysisPersistence
    def self.persist!(analyzed_signals:, analysis_date: Date.current, enqueue_alerts: true)
      new(analyzed_signals:, analysis_date:, enqueue_alerts:).persist!
    end

    def initialize(analyzed_signals:, analysis_date:, enqueue_alerts:)
      @analyzed_signals = Array(analyzed_signals)
      @analysis_date = analysis_date
      @enqueue_alerts = enqueue_alerts
    end

    def persist!
      created_ids = []
      recommendation_ids = @analyzed_signals.map { |row| row[:signal_recommendation_id] }
      existing_by_recommendation_id = SignalAnalysis.for_date(@analysis_date)
        .where(signal_recommendation_id: recommendation_ids)
        .index_by(&:signal_recommendation_id)

      SignalAnalysis.transaction do
        @analyzed_signals.each do |analysis_data|
          recommendation = SignalRecommendation.find(analysis_data[:signal_recommendation_id])
          recommendation.update!(
            breakout_trade_score: analysis_data[:breakout_score]&.round,
            compounder_score: analysis_data[:compounder_score]&.round,
            theme_alignment_score: analysis_data[:theme_alignment_score]&.round,
            dividend_yield: analysis_data[:dividend_yield] || recommendation.dividend_yield,
            dividend_growth_rate: analysis_data[:dividend_growth_rate] || recommendation.dividend_growth_rate,
            payout_ratio: analysis_data[:payout_ratio] || recommendation.payout_ratio,
            price_return_1y: analysis_data[:price_return_1y] || recommendation.price_return_1y,
            price_return_3y: analysis_data[:price_return_3y] || recommendation.price_return_3y,
            total_return_1y: analysis_data[:total_return_1y] || recommendation.total_return_1y,
            total_return_3y: analysis_data[:total_return_3y] || recommendation.total_return_3y
          )

          attrs = analysis_attributes_for(analysis_data)
          analysis = existing_by_recommendation_id[analysis_data[:signal_recommendation_id]]

          if analysis.present?
            analysis.update!(attrs)
          else
            analysis = SignalAnalysis.create!(attrs)
          end

          created_ids << analysis.id
          SignalIntradayState.where(signal_recommendation_id: analysis.signal_recommendation_id).update_all(signal_analysis_id: analysis.id)
        end
      end

      Signals::GenerateAlertsJob.perform_later(signal_analysis_ids: created_ids) if @enqueue_alerts && created_ids.any?
      SignalAnalysis.where(id: created_ids).to_a
    end

    private

    def analysis_attributes_for(analysis_data)
      {
        signal_recommendation_id: analysis_data[:signal_recommendation_id],
        analysis_date: @analysis_date,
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
        trend_quality_score: analysis_data[:trend_quality_score],
        volatility_control_score: analysis_data[:volatility_control_score],
        pullback_quality_score: analysis_data[:pullback_quality_score],
        valuation_extension_score: analysis_data[:valuation_extension_score],
        dividend_quality_score: analysis_data[:dividend_quality_score],
        theme_alignment_score: analysis_data[:theme_alignment_score],
        dividend_yield: analysis_data[:dividend_yield],
        dividend_growth_rate: analysis_data[:dividend_growth_rate],
        payout_ratio: analysis_data[:payout_ratio],
        years_of_dividend_growth: analysis_data[:years_of_dividend_growth],
        price_return_1y: analysis_data[:price_return_1y],
        price_return_3y: analysis_data[:price_return_3y],
        total_return_1y: analysis_data[:total_return_1y],
        total_return_3y: analysis_data[:total_return_3y],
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
      }
    end

    def serialize_text_list(value)
      Array(value).reject(&:blank?).to_json
    end
  end
end
