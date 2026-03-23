require "test_helper"

class MarketData::QuoteFetcherTest < ActiveSupport::TestCase
  test "stub mode returns structured data for a symbol" do
    quote = with_env("MARKET_DATA_PROVIDER" => nil) do
      MarketData::QuoteFetcher.fetch("NVDA")
    end

    assert_equal "NVDA", quote[:symbol]
    assert_kind_of Numeric, quote[:price]
    assert_kind_of Numeric, quote[:day_high]
    assert_kind_of Numeric, quote[:day_low]
    assert_kind_of Integer, quote[:volume]
    assert_kind_of Time, quote[:as_of]
    assert_equal "stub", quote[:provider]
    assert_equal false, quote[:fallback_used]
    assert_equal "ok", quote[:quote_quality]

    # Price should be reasonable (within ±50% of base price)
    assert_includes 437.75..1312.25, quote[:price]
  end

  test "stub mode returns consistent structure for different symbols" do
    symbols = ["AAPL", "MSFT", "NVDA"]
    quotes = with_env("MARKET_DATA_PROVIDER" => nil) do
      symbols.map { |symbol| MarketData::QuoteFetcher.fetch(symbol) }
    end

    quotes.each do |quote|
      expected_keys = [:symbol, :price, :day_high, :day_low, :volume, :as_of, :provider, :fallback_used, :quote_quality, :returned_symbol, :error, :warnings]
      assert_equal expected_keys.sort, quote.keys.sort
      assert_kind_of String, quote[:symbol]
      assert_kind_of Numeric, quote[:price]
      assert_kind_of Numeric, quote[:day_high]
      assert_kind_of Numeric, quote[:day_low]
      assert_kind_of Integer, quote[:volume]
      assert_kind_of Time, quote[:as_of]
    end
  end

  test "stub mode varies deterministically by symbol" do
    quote_a, quote_b = with_env("MARKET_DATA_PROVIDER" => nil) do
      [
        MarketData::QuoteFetcher.fetch("ABSI"),
        MarketData::QuoteFetcher.fetch("ORBS")
      ]
    end

    refute_equal quote_a[:price], quote_b[:price]
    refute_equal quote_a[:volume], quote_b[:volume]
    assert_equal "ABSI", quote_a[:returned_symbol]
    assert_equal "ORBS", quote_b[:returned_symbol]
  end

  test "real provider failures fall back explicitly" do
    fake_provider = Class.new do
      def fetch_many(_symbols)
        raise StandardError, "provider timed out"
      end
    end.new

    quote = with_env("MARKET_DATA_PROVIDER" => "twelvedata") do
      MarketData::QuoteFetcher.fetch("AAPL", provider_override: fake_provider)
    end

    assert_equal "AAPL", quote[:symbol]
    assert_equal "twelvedata", quote[:provider]
    assert_equal true, quote[:fallback_used]
    assert_equal "fallback", quote[:quote_quality]
    assert_match "provider timed out", quote[:error]
  end

  test "fetch delegates to fetch_many and returns the requested symbol" do
    fake_provider = Class.new do
      attr_reader :calls

      def initialize
        @calls = []
      end

      def fetch_many(symbols)
        @calls << symbols
        {
          "MSFT" => {
            symbol: "MSFT",
            price: 411.25,
            as_of: Time.current,
            provider: "fake",
            fallback_used: false,
            quote_quality: "ok"
          }
        }
      end
    end.new

    quote = with_env("MARKET_DATA_PROVIDER" => "twelvedata") do
      MarketData::QuoteFetcher.fetch("msft", provider_override: fake_provider)
    end

    assert_equal [["MSFT"]], fake_provider.calls
    assert_equal "MSFT", quote[:symbol]
    assert_equal "fake", quote[:provider]
    assert_equal 411.25, quote[:price]
  end

  test "fetch_many returns per-symbol results without leaking prices across symbols" do
    fake_provider = Class.new do
      def fetch_many(symbols)
        {
          "AAPL" => {
            symbol: "AAPL",
            price: 222.11,
            as_of: Time.current,
            provider: "twelvedata",
            fallback_used: false,
            quote_quality: "ok"
          },
          "MSFT" => {
            symbol: "MSFT",
            price: 433.22,
            as_of: Time.current,
            provider: "twelvedata",
            fallback_used: false,
            quote_quality: "ok"
          },
          "NVDA" => {
            symbol: "NVDA",
            price: nil,
            as_of: Time.current,
            provider: "twelvedata",
            fallback_used: true,
            quote_quality: "fallback",
            error: "invalid_symbol"
          }
        }.slice(*symbols)
      end
    end.new

    quotes = with_env("MARKET_DATA_PROVIDER" => "twelvedata") do
      MarketData::QuoteFetcher.fetch_many(%w[AAPL MSFT NVDA], provider_override: fake_provider)
    end

    assert_equal %w[AAPL MSFT NVDA], quotes.keys
    assert_equal 222.11, quotes["AAPL"][:price]
    assert_equal 433.22, quotes["MSFT"][:price]
    refute_equal quotes["AAPL"][:price], quotes["MSFT"][:price]
    assert_nil quotes["NVDA"][:price]
    assert_equal true, quotes["NVDA"][:fallback_used]
    assert_equal "invalid_symbol", quotes["NVDA"][:error]
  end

  private

  def with_env(overrides)
    original = overrides.keys.index_with { |key| ENV[key] }
    overrides.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    original.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end
end
