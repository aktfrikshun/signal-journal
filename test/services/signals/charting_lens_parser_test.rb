require "test_helper"

class Signals::ChartingLensParserTest < ActiveSupport::TestCase
  test "parses sample ChartingLens text and extracts key fields" do
    sample_text = <<~TEXT
      AI Buy Signals (12 Active, 13 Watchlist)
      Active - In Profit
      MRVL
      📈
      Entry Score: 85
      Entry: $87.67 on 2026-03-12 | Held: 6d
      PE: 28.6 | Analyst Upside: +37.1%
      +0.27% ($87.91)
      TP: $96.44 (+10%) | SL: $83.29 (-5%)
      Currently 17% above the support at $81.28, with strong momentum. Needs to clear $94.69 resistance to continue the bullish trend.
      Historical: 42% win rate across 12 similar trades
    TEXT

    results = Signals::ChartingLensParser.parse(sample_text)
    assert_equal 1, results.size
    result = results.first

    assert_equal "MRVL", result[:symbol]
    assert_equal 85, result[:entry_score]
    assert_equal 87.67, result[:chartinglens_entry_price]
    assert_equal 96.44, result[:target_price]
    assert_equal 83.29, result[:stop_loss_price]
    assert_equal 37.1, result[:analyst_upside]
    assert_equal 42.0, result[:win_rate]
    assert_equal 6, result[:held_days]
    assert_equal 81.28, result[:support_price]
    assert_equal 94.69, result[:resistance_price]
    assert_equal "ChartingLens", result[:source]
    assert result[:signal_snapshot].present?
  end

  test "handles blank text gracefully" do
    result = Signals::ChartingLensParser.parse("")
    assert_empty result

    result = Signals::ChartingLensParser.parse(nil)
    assert_empty result
  end

  test "handles partial parsing" do
    partial_text = "AAPL\nEntry Score: 90\nTP: $200"
    results = Signals::ChartingLensParser.parse(partial_text)
    assert_equal 1, results.size
    result = results.first

    assert_equal "AAPL", result[:symbol]
    assert_equal 90, result[:entry_score]
    assert_equal 200.0, result[:target_price]
    assert_equal "ChartingLens", result[:source]
    assert result[:signal_snapshot].present?
  end

  test "parses multiple signals from a single paste" do
    multi_signal_text = <<~TEXT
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

    results = Signals::ChartingLensParser.parse(multi_signal_text)
    assert_equal 2, results.size

    mrvl_signal = results.find { |r| r[:symbol] == "MRVL" }
    assert_equal 85, mrvl_signal[:entry_score]
    assert_equal 87.67, mrvl_signal[:chartinglens_entry_price]
    assert_equal 96.44, mrvl_signal[:target_price]
    assert mrvl_signal[:signal_snapshot].present?

    aapl_signal = results.find { |r| r[:symbol] == "AAPL" }
    assert_equal 90, aapl_signal[:entry_score]
    assert_equal 150.00, aapl_signal[:chartinglens_entry_price]
    assert_equal 165.00, aapl_signal[:target_price]
    assert aapl_signal[:signal_snapshot].present?
  end

  test "parses newer ChartingLens phrasing for support and breakout resistance" do
    sample_text = <<~TEXT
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

    result = Signals::ChartingLensParser.parse(sample_text).first

    assert_equal "NCLH", result[:symbol]
    assert_equal 18.07, result[:support_price]
    assert_equal 20.82, result[:resistance_price]
    assert_equal 80.0, result[:win_rate]
  end
end
