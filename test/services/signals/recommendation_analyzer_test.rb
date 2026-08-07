require "test_helper"

class Signals::RecommendationAnalyzerTest < ActiveSupport::TestCase
  class FakeTimeSeriesFetcher
    def initialize(payloads = {})
      @payloads = payloads
    end

    def fetch(symbol)
      @payloads.fetch(symbol.to_s.upcase) do
        { symbol: symbol.to_s.upcase, provider: "test", candles: [], unavailable_reason: "missing_fixture" }
      end
    end
  end

  setup do
    @sequence = 0
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  def create_signal(attributes = {})
    @sequence += 1
    SignalRecommendation.create!(
      {
        symbol: "NVDA#{@sequence}",
        source: "AnalyzerTest#{@sequence}",
        recommendation_date: Date.current,
        status: "new",
        entry_score: 86,
        win_rate: 62,
        analyst_upside: 24,
        chartinglens_entry_price: 100,
        target_price: 130,
        stop_loss_price: 90,
        support_price: 96,
        resistance_price: 110,
        last_price: 108,
        latest_price_at: Time.current
      }.merge(attributes)
    )
  end

  def bullish_time_series(symbol, closes:)
    {
      symbol: symbol,
      provider: "twelvedata",
      candles: closes.each_with_index.map do |close, index|
        {
          timestamp: (Date.current - (closes.length - index).days).to_time,
          close: close.to_f,
          high: (close + 1).to_f,
          low: (close - 1).to_f,
          open: (close - 0.5).to_f,
          volume: 100_000 + index
        }
      end,
      unavailable_reason: nil
    }
  end

  test "buy_now requires score, momentum, breakout, and clean quote gates" do
    signal = create_signal(
      symbol: "EXE",
      resistance_price: 118,
      last_price: 119,
      target_price: 155,
      stop_loss_price: 110
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "EXE" => bullish_time_series("EXE", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "buy_now", result[:recommendation]
    assert result[:buy_now_eligible]
    assert_operator result[:deterministic_score], :>=, 70
    assert_operator result[:momentum_score], :>=, 20
    assert_operator result[:breakout_score], :>=, 20
  end

  test "breakout score components compose the canonical ranking score" do
    signal = create_signal(
      entry_score: 86,
      win_rate: 62,
      analyst_upside: 24
    )
    metrics = {
      reward_risk_ratio: 2.4,
      in_entry_zone: true,
      upside_pct: 20,
      near_target: false,
      below_stop: false
    }

    scorecard = Signals::Scoring::BreakoutScorer.new(
      recommendation: signal,
      metrics: metrics,
      missing_fields: [],
      has_open_trade: false,
      theme_score: 15,
      weights: Signals::RecommendationAnalyzer::SCORE_WEIGHTS
    ).scorecard
    components = scorecard.components.index_by { |component| component[:name] }

    assert_equal 25.0, components[:entry_score][:value]
    assert_equal 15.0, components[:win_rate][:value]
    assert_equal 15.0, components[:analyst_upside][:value]
    assert_equal 20.0, components[:reward_risk][:value]
    assert_equal 10.0, components[:entry_zone][:value]
    assert_equal 5.0, components[:upside_remaining][:value]
    assert_equal 5.0, components[:theme_alignment_bonus][:value]
    assert_equal 95.0, scorecard.total
  end

  test "trend score components compose the canonical ranking score" do
    trend = {
      above_20: true,
      above_50: true,
      pullback_held: true,
      higher_lows: true,
      moderate_volatility: true,
      erratic: false,
      trend_broken: false
    }
    quote_flags = { quote_quality: "ok" }

    scorecard = Signals::Scoring::TrendScorer.new(
      missing_fields: [],
      quote_flags: quote_flags,
      trend: trend,
      theme_score: 20
    ).scorecard
    components = scorecard.components.index_by { |component| component[:name] }

    assert_equal 15.0, components[:above_20_day][:value]
    assert_equal 15.0, components[:above_50_day][:value]
    assert_equal 10.0, components[:pullback_held][:value]
    assert_equal 10.0, components[:higher_lows][:value]
    assert_equal 10.0, components[:moderate_volatility][:value]
    assert_equal 5.0, components[:quote_quality][:value]
    assert_equal 20.0, components[:theme_alignment_bonus][:value]
    assert_equal 85.0, scorecard.total
  end

  test "dividend score components compose the canonical ranking score" do
    signal = create_signal(
      strategy_type: "dividend_compounder",
      dividend_yield: 2.8,
      dividend_growth_years: 29
    )
    trend = {
      positive_trend: true,
      above_50: true,
      yield_trap: false,
      trend_broken: false,
      erratic: false
    }
    quote_flags = { quote_quality: "ok" }

    scorecard = Signals::Scoring::DividendScorer.new(
      recommendation: signal,
      missing_fields: [],
      quote_flags: quote_flags,
      trend: trend,
      theme_score: 20
    ).scorecard
    components = scorecard.components.index_by { |component| component[:name] }

    assert_equal 15.0, components[:dividend_yield][:value]
    assert_equal 15.0, components[:dividend_growth][:value]
    assert_equal 10.0, components[:dividend_growth_quality_bonus][:value]
    assert_equal 10.0, components[:positive_trend][:value]
    assert_equal 10.0, components[:above_50_day][:value]
    assert_equal 5.0, components[:quote_quality][:value]
    assert_equal 20.0, components[:theme_alignment_bonus][:value]
    assert_equal 85.0, scorecard.total
  end

  test "ranking_score remains the canonical overall score for breakout analysis" do
    signal = create_signal(
      symbol: "RANK1",
      resistance_price: 118,
      last_price: 119,
      target_price: 155,
      stop_loss_price: 110
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "RANK1" => bullish_time_series("RANK1", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    component_total = result.dig(:metadata, :score_components).sum { |component| component[:value].to_f }.clamp(0, 100)

    assert_equal result[:ranking_score], result[:deterministic_score]
    assert_equal component_total, result[:ranking_score]
  end

  test "ranking_score remains the canonical overall score for trend analysis" do
    signal = create_signal(
      symbol: "PWR2",
      source: "ThemeWatch",
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      sub_theme: "transmission",
      asset_intensity_score: 2,
      last_price: 154,
      chartinglens_entry_price: nil,
      target_price: nil,
      stop_loss_price: nil,
      entry_score: nil
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "PWR2" => bullish_time_series("PWR2", closes: (100..154).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    component_total = result.dig(:metadata, :score_components).sum { |component| component[:value].to_f }.clamp(0, 100)

    assert_equal result[:ranking_score], result[:deterministic_score]
    assert_equal component_total, result[:ranking_score]
  end

  test "strong setup stays watch without momentum confirmation" do
    signal = create_signal(symbol: "MRVL", resistance_price: 118, last_price: 108)
    fetcher = FakeTimeSeriesFetcher.new(
      "MRVL" => bullish_time_series("MRVL", closes: [110] * 25)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "watch", result[:recommendation]
    assert_not result[:buy_now_eligible]
    assert_includes result[:bad_reasons].join(" "), "Momentum confirmation is still missing"
  end

  test "strong near-breakout watch becomes a rare starter candidate" do
    signal = create_signal(
      symbol: "CRWV",
      resistance_price: 114,
      last_price: 111,
      target_price: 132,
      stop_loss_price: 101,
      entry_score: 82,
      win_rate: 57,
      analyst_upside: 22
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "CRWV" => bullish_time_series("CRWV", closes: [95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 104.5, 105, 105.5, 106, 106.5, 107, 107.5, 108, 108.5, 109, 109.5, 110, 110.5, 111, 111.5, 112, 112.2, 112.4, 112.6, 112.8])
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "watch", result[:recommendation]
    assert_not result[:buy_now_eligible]
    assert_equal true, result[:starter_candidate]
    assert_equal "early", result[:entry_timing]
    assert_operator result[:pre_breakout_score], :>=, 45
    assert_includes result[:starter_candidate_reasons].join(" "), "Deterministic score stayed strong enough for an early look"
  end

  test "buy now breakout setup classifies as optimal entry timing" do
    signal = create_signal(
      symbol: "OPT1",
      resistance_price: 118,
      last_price: 119,
      target_price: 155,
      stop_loss_price: 110
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "OPT1" => bullish_time_series("OPT1", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert result[:buy_now_eligible]
    assert_equal "optimal", result[:entry_timing]
  end

  test "near target breakout setup classifies as late entry timing" do
    signal = create_signal(symbol: "LATE1", last_price: 127, target_price: 130, resistance_price: 120)
    fetcher = FakeTimeSeriesFetcher.new(
      "LATE1" => bullish_time_series("LATE1", closes: (100..129).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "late", result[:entry_timing]
  end

  test "weak watch setup does not become a starter candidate" do
    signal = create_signal(
      symbol: "NOISE",
      entry_score: 61,
      win_rate: 33,
      analyst_upside: 11,
      resistance_price: 118,
      last_price: 107,
      target_price: 122,
      stop_loss_price: 99
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "NOISE" => bullish_time_series("NOISE", closes: [110] * 30)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_includes %w[watch skip], result[:recommendation]
    assert_not result[:buy_now_eligible]
    assert_equal false, result[:starter_candidate]
    assert_operator result[:pre_breakout_score], :<, 45
  end

  test "buy_now remains stricter than starter candidate" do
    signal = create_signal(
      symbol: "EXE2",
      resistance_price: 118,
      last_price: 119,
      target_price: 155,
      stop_loss_price: 110
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "EXE2" => bullish_time_series("EXE2", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "buy_now", result[:recommendation]
    assert_equal false, result[:starter_candidate]
    assert_operator result[:pre_breakout_score], :>=, 0
  end

  test "does not recommend buy_now when open trade already exists" do
    signal = create_signal(symbol: "MSFT")
    Trade.create!(signal_recommendation: signal, entry_price: 105, state: "open")
    fetcher = FakeTimeSeriesFetcher.new(
      "MSFT" => bullish_time_series("MSFT", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal.reload],
      time_series_fetcher: fetcher
    ).first

    assert_equal true, result[:has_open_trade]
    assert_not_equal "buy_now", result[:recommendation]
    assert_includes result[:bad_reasons], "An open trade already exists for this setup"
  end

  test "incomplete rows never become buy_now" do
    signal = create_signal(symbol: "AMD", target_price: nil, stop_loss_price: nil)
    fetcher = FakeTimeSeriesFetcher.new(
      "AMD" => bullish_time_series("AMD", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_not result[:buy_now_eligible]
    assert_not_equal "buy_now", result[:recommendation]
    assert_includes result[:missing_fields], "target"
    assert_includes result[:missing_fields], "stop"
  end

  test "rows too close to target do not become buy_now" do
    signal = create_signal(symbol: "NTAP", last_price: 127, target_price: 130, resistance_price: 120)
    fetcher = FakeTimeSeriesFetcher.new(
      "NTAP" => bullish_time_series("NTAP", closes: (100..129).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_not result[:buy_now_eligible]
    assert_not_equal "buy_now", result[:recommendation]
    assert_includes result[:bad_reasons].join(" "), "too close to the target"
  end

  test "fallback quote rows do not become buy_now" do
    signal = create_signal(symbol: "ORBS")
    fetcher = FakeTimeSeriesFetcher.new(
      "ORBS" => bullish_time_series("ORBS", closes: (90..119).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      quote_quality_summary: {
        status: "warning",
        warnings: ["fallback"],
        per_symbol: {
          "ORBS" => { status: "fallback", provider: "twelvedata", fallback_used: true, warnings: ["fallback"] }
        }
      },
      time_series_fetcher: fetcher
    ).first

    assert_not result[:buy_now_eligible]
    assert_equal "watch", result[:recommendation]
    assert_includes result[:bad_reasons], "Quote uses fallback data"
  end

  test "no breakout confirmation prevents buy_now" do
    signal = create_signal(
      symbol: "NOBR",
      resistance_price: 118,
      last_price: 113,
      target_price: 155,
      stop_loss_price: 108
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "NOBR" => bullish_time_series("NOBR", closes: [90, 91, 92, 93, 94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 112.2, 112.4, 112.6, 112.8, 113.0, 113.1, 113.2])
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_not result[:buy_now_eligible]
    assert_not_equal "buy_now", result[:recommendation]
    assert_operator result[:breakout_score], :<, Signals::RecommendationAnalyzer::BUY_NOW_MIN_BREAKOUT
    assert_includes result[:bad_reasons].join(" "), "Breakout has not triggered yet"
  end

  test "trend compounder uses trend scoring and theme alignment" do
    signal = create_signal(
      symbol: "PWR",
      source: "ThemeWatch",
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      sub_theme: "transmission",
      asset_intensity_score: 2,
      last_price: 154,
      price_return_1y: 22.5,
      price_return_3y: 64.0,
      total_return_1y: 22.5,
      total_return_3y: 64.0,
      chartinglens_entry_price: nil,
      target_price: nil,
      stop_loss_price: nil,
      entry_score: nil
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "PWR" => bullish_time_series("PWR", closes: (100..154).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "trend_compounder", result[:strategy_type]
    assert_includes %w[watch skip], result[:recommendation]
    assert_operator result[:compounder_score], :>=, 35
    assert_equal 22.5, result[:price_return_1y]
    assert_equal 64.0, result[:total_return_3y]
    assert_operator result[:trend_quality_score], :>=, 20
    assert_operator result[:volatility_control_score], :>=, 10
    assert_equal Signals::ThemePolicy.score(signal), result[:theme_alignment_score]
    assert_equal "supportive", result.dig(:metadata, :compounder_explanation, :theme_alignment, :status)
  end

  test "late breakout entry is downgraded and starter status is cleared" do
    signal = create_signal(
      symbol: "LATE2",
      resistance_price: 118,
      last_price: 128,
      target_price: 130,
      stop_loss_price: 110
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "LATE2" => bullish_time_series("LATE2", closes: (99..128).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "late", result[:entry_timing]
    assert_equal "skip", result[:recommendation]
    assert_not result[:buy_now_eligible]
    assert_equal false, result[:starter_candidate]
    assert_includes result.dig(:metadata, :playbook_guardrails), "Late entry: recommendation downgraded"
  end

  test "compounders do not inherit breakout gating" do
    signal = create_signal(
      symbol: "CMPD",
      source: "ThemeWatch",
      strategy_type: "trend_compounder",
      theme: "power_demand",
      sub_theme: "transmission",
      asset_intensity_score: 2,
      last_price: 154,
      chartinglens_entry_price: nil,
      target_price: nil,
      stop_loss_price: nil,
      resistance_price: 118,
      entry_score: nil
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "CMPD" => bullish_time_series("CMPD", closes: (100..154).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "trend_compounder", result[:strategy_type]
    assert_nil result[:breakout_score]
    assert_not result[:buy_now_eligible]
    assert_nil result[:pre_breakout_score]
    assert_equal [], result.dig(:metadata, :breakout_flags)
    assert_not_includes result.dig(:metadata, :playbook_guardrails), "No breakout confirmation: buy_now blocked"
  end

  test "trend compounder classifies as optimal when pullback held and trend is stable" do
    signal = create_signal(
      symbol: "TOPT",
      source: "ThemeWatch",
      strategy_type: "trend_compounder",
      theme: "grid_infrastructure",
      last_price: 126,
      chartinglens_entry_price: nil,
      target_price: nil,
      stop_loss_price: nil,
      entry_score: nil
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "TOPT" => bullish_time_series("TOPT", closes: [100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126])
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "optimal", result[:entry_timing]
  end

  test "trend compounder classifies as early when trend is forming but unclear" do
    signal = create_signal(
      symbol: "TEAR",
      source: "ThemeWatch",
      strategy_type: "trend_compounder",
      theme: "general",
      last_price: 106,
      chartinglens_entry_price: nil,
      target_price: nil,
      stop_loss_price: nil,
      entry_score: nil
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "TEAR" => bullish_time_series("TEAR", closes: [100, 101, 102, 103, 104, 105, 104, 105, 106, 105, 106, 107, 106, 107, 108, 107, 108, 109, 108, 109, 110, 109, 110, 109, 108, 107, 106, 105, 106, 106])
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "early", result[:entry_timing]
  end

  test "trend compounder classifies as late when price is extended above trend" do
    signal = create_signal(
      symbol: "TLATE",
      source: "ThemeWatch",
      strategy_type: "trend_compounder",
      theme: "power_demand",
      last_price: 150,
      chartinglens_entry_price: nil,
      target_price: nil,
      stop_loss_price: nil,
      entry_score: nil
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "TLATE" => bullish_time_series("TLATE", closes: [100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, 126, 128, 135, 150])
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "late", result[:entry_timing]
  end

  test "dividend compounder flags a strong compounder when dividend and trend quality align" do
    signal = create_signal(
      symbol: "NEE",
      source: "Manual",
      strategy_type: "dividend_compounder",
      theme: "utility_scale_energy",
      sub_theme: "utility",
      asset_intensity_score: 3,
      dividend_yield: 2.8,
      dividend_growth_years: 29,
      dividend_growth_rate: 8.2,
      payout_ratio: 59.0,
      price_return_1y: 14.0,
      price_return_3y: 41.0,
      total_return_1y: 16.8,
      total_return_3y: 49.4,
      chartinglens_entry_price: nil,
      target_price: nil,
      stop_loss_price: nil,
      entry_score: nil
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "NEE" => bullish_time_series("NEE", closes: [50, 50.5, 51, 51.5, 52, 52.5, 53, 53.5, 54, 54.5, 55, 55.5, 56, 56.5, 57, 57.5, 58, 58.5, 59, 59.5, 60, 60.5, 61, 61.5, 62, 62.5, 63, 63.5, 64, 64.5])
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    assert_equal "dividend_compounder", result[:strategy_type]
    assert_includes %w[buy_now watch], result[:recommendation]
    assert_operator result[:deterministic_score], :>=, 70
    assert_operator result[:compounder_score], :>=, 35
    assert_operator result[:dividend_quality_score], :>=, 20
    assert_equal 2.8, result[:dividend_yield]
    assert_equal 16.8, result[:total_return_1y]
    assert_equal 59.0, result[:payout_ratio]
  end

  test "low confidence ranking is penalized relative to a comparable high confidence setup" do
    signal = create_signal(
      symbol: "CONF1",
      resistance_price: 118,
      last_price: 119,
      target_price: 155,
      stop_loss_price: 110
    )
    fetcher = FakeTimeSeriesFetcher.new(
      "CONF1" => bullish_time_series("CONF1", closes: (90..119).to_a)
    )

    high_confidence = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      time_series_fetcher: fetcher
    ).first

    low_confidence = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      quote_quality_summary: {
        status: "warning",
        warnings: ["fallback"],
        per_symbol: {
          "CONF1" => { status: "fallback", provider: "twelvedata", fallback_used: true, warnings: ["fallback"] }
        }
      },
      time_series_fetcher: fetcher
    ).first

    assert_equal "high", high_confidence[:confidence]
    assert_equal "low", low_confidence[:confidence]
    assert_operator high_confidence[:ranking_score], :>, low_confidence[:ranking_score]
    assert_operator low_confidence[:deterministic_score], :>=, low_confidence[:ranking_score]
    assert_includes low_confidence.dig(:metadata, :playbook_guardrails), "Low confidence: ranking penalized unless an exceptional reason exists"
  end

  test "pre_breakout_score penalizes suspect quotes" do
    signal = create_signal(symbol: "ORB2", resistance_price: 115, last_price: 111)
    fetcher = FakeTimeSeriesFetcher.new(
      "ORB2" => bullish_time_series("ORB2", closes: (90..111).to_a)
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      quote_quality_summary: {
        status: "warning",
        warnings: ["fallback"],
        per_symbol: {
          "ORB2" => { status: "fallback", provider: "twelvedata", fallback_used: true, warnings: ["fallback"] }
        }
      },
      time_series_fetcher: fetcher
    ).first

    assert_equal "watch", result[:recommendation]
    assert_not result[:starter_candidate]
    assert_operator result[:pre_breakout_score], :<, 45
  end

  test "suspect quotes do not force a strong breakout watch into skip via bogus timing math" do
    signal = create_signal(
      symbol: "REP0",
      entry_score: 82,
      win_rate: 61,
      analyst_upside: 22,
      chartinglens_entry_price: 5,
      target_price: 6,
      stop_loss_price: 4,
      last_price: 100.12
    )

    result = Signals::RecommendationAnalyzer.analyze(
      recommendations: [signal],
      quote_quality_summary: {
        status: "suspect",
        warnings: ["repeated identical prices"],
        per_symbol: {
          "REP0" => { status: "suspect", provider: "stub", warnings: ["repeated identical prices"] }
        }
      },
      time_series_fetcher: FakeTimeSeriesFetcher.new
    ).first

    assert_equal "watch", result[:recommendation]
    assert_equal "suspect", result.dig(:metadata, :quote_quality)
    assert_equal "low", result[:confidence]
  end
end
