require "test_helper"

class SignalRecommendationsParseFlowTest < ActionDispatch::IntegrationTest
  test "new signal page disables turbo for parse form" do
    get new_signal_recommendation_path

    assert_response :success
    assert_match 'action="/signal_recommendations/parse_signal"', response.body
    assert_match 'data-turbo="false"', response.body
  end

  test "parse signal pre-fills the single-signal form from ChartingLens text" do
    post parse_signal_signal_recommendations_path, params: {
      signal_snapshot: <<~TEXT
        Active - In Profit
        NCLH
        📈
        Entry Score: 80
        Entry: $20.16 on 2026-04-08 | Held: 0d
        PE: 21.9|Analyst Upside: +29.3%
        +0%($20.16)
        TP: $22.18 (+10%) | SL: $19.15 (-5%)
        Currently at $20.16, it’s positioned well above the $18.07 support (4 touches). A breakout above $20.82 resistance could provide momentum for a further rally.
        Historical: 80% win rate across 10 similar trades
      TEXT
    }

    assert_response :success
    assert_match "New Signal Recommendation", response.body
    assert_match 'value="NCLH"', response.body
    assert_match 'value="80"', response.body
    assert_match 'value="20.16"', response.body
    assert_match 'value="22.18"', response.body
    assert_match 'value="19.15"', response.body
    assert_match 'value="18.07"', response.body
    assert_match 'value="20.82"', response.body
  end

  test "parse signal renders batch review for multiple ChartingLens signals" do
    post parse_signal_signal_recommendations_path, params: {
      signal_snapshot: <<~TEXT
        Active - In Profit
        MRVL
        📈
        Entry Score: 85
        Entry: $87.67
        TP: $96.44

        Active - Pullback
        AAPL
        📈
        Entry Score: 90
        Entry: $150.00
        TP: $165.00
      TEXT
    }

    assert_response :success
    assert_match "Review Parsed Signals", response.body
    assert_match 'name="parsed_signals[0][symbol]"', response.body
    assert_match 'name="parsed_signals[1][symbol]"', response.body
    assert_match "MRVL", response.body
    assert_match "AAPL", response.body
  end

  test "parse signal accepts nested signal snapshot params for compatibility" do
    post parse_signal_signal_recommendations_path, params: {
      signal_recommendation: {
        signal_snapshot: <<~TEXT
          Active - In Profit
          NCLH
          📈
          Entry Score: 80
          Entry: $20.16 on 2026-04-08 | Held: 0d
          TP: $22.18 (+10%) | SL: $19.15 (-5%)
        TEXT
      }
    }

    assert_response :success
    assert_match 'value="NCLH"', response.body
    assert_match 'value="80"', response.body
  end
end
