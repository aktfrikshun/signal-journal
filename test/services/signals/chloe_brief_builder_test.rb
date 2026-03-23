require "test_helper"

class Signals::ChloeBriefBuilderTest < ActiveSupport::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
    @sequence = 0
  end

  def create_analysis(symbol:, recommendation:, deterministic_score:, quote_quality: "ok", fallback_used: false, data_incomplete: false)
    @sequence += 1
    signal = SignalRecommendation.create!(
      symbol: symbol,
      source: "ChloeBriefTest#{@sequence}",
      recommendation_date: Date.current,
      status: "new",
      entry_score: 80,
      win_rate: 55,
      chartinglens_entry_price: 100,
      target_price: 120,
      stop_loss_price: 95,
      last_price: 105,
      latest_price_at: Time.current
    )

    SignalAnalysis.create!(
      signal_recommendation: signal,
      analysis_date: Date.current,
      source: "rules",
      recommendation: recommendation,
      confidence: "medium",
      deterministic_score: deterministic_score,
      ranking_score: deterministic_score,
      momentum_score: 18,
      breakout_score: 14,
      buy_now_eligible: false,
      reward_risk_ratio: 2.1,
      paper_return_pct: 2.5,
      summary: "Worth watching for confirmation.",
      good_reasons: ["Strong setup"].to_json,
      bad_reasons: ["Needs confirmation"].to_json,
      what_to_watch: ["Watch resistance"].to_json,
      metadata: {
        quote_quality: quote_quality,
        quote_fallback_used: fallback_used,
        missing_fields: data_incomplete ? ["target"] : []
      }.to_json
    )
  end

  test "includes expected header summary and top watch candidates" do
    create_analysis(symbol: "BUY1", recommendation: "buy_now", deterministic_score: 80)
    create_analysis(symbol: "WATCH1", recommendation: "watch", deterministic_score: 72)
    create_analysis(symbol: "WATCH2", recommendation: "watch", deterministic_score: 69)
    create_analysis(symbol: "WATCH3", recommendation: "watch", deterministic_score: 65)
    create_analysis(symbol: "WATCH4", recommendation: "watch", deterministic_score: 61)
    create_analysis(symbol: "WATCH5", recommendation: "watch", deterministic_score: 58)
    create_analysis(symbol: "WATCH6", recommendation: "watch", deterministic_score: 55)

    builder = Signals::ChloeBriefBuilder.new(analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation))
    text = builder.to_text

    assert_match "Signal Journal Chloe Brief", text
    assert_match "Signals analyzed: 7", text
    assert_match "Buy now: 1", text
    assert_match "Watch: 6", text
    assert_match "1. BUY1", text
    assert_match "2. WATCH1", text
    refute_match "WATCH6", text
  end

  test "excludes fallback and incomplete names by default" do
    create_analysis(symbol: "CLEAN1", recommendation: "watch", deterministic_score: 70)
    create_analysis(symbol: "FALL1", recommendation: "watch", deterministic_score: 75, quote_quality: "fallback", fallback_used: true)
    create_analysis(symbol: "MISS1", recommendation: "watch", deterministic_score: 72, data_incomplete: true)

    builder = Signals::ChloeBriefBuilder.new(analyses: SignalAnalysis.for_date(Date.current).includes(:signal_recommendation))
    text = builder.to_text

    assert_match "CLEAN1", text
    refute_match "FALL1", text
    refute_match "MISS1", text
    assert_equal 1, builder.selected_analyses.size
    assert_equal 1, builder.excluded_summary[:fallback_or_suspect_count]
    assert_equal 1, builder.excluded_summary[:incomplete_count]
  end
end
