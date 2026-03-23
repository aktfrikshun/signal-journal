require "test_helper"

class MarketData::Providers::TwelveDataProviderTest < ActiveSupport::TestCase
  test "fetch_many parses real-symbol batch payloads with provider metadata" do
    provider = MarketData::Providers::TwelveDataProvider.new(api_key: "test-key")
    payload = {
      "AAPL" => {
        "symbol" => "AAPL",
        "close" => "212.44",
        "high" => "213.70",
        "low" => "209.81",
        "volume" => "55234112",
        "datetime" => "2026-03-20 15:59:00"
      },
      "NVDA" => {
        "symbol" => "NVDA",
        "close" => "118.91",
        "high" => "120.01",
        "low" => "117.52",
        "volume" => "44123987",
        "datetime" => "2026-03-20 15:59:00"
      },
      "MSFT" => {
        "symbol" => "MSFT",
        "close" => "428.10",
        "high" => "430.45",
        "low" => "424.33",
        "volume" => "21873456",
        "datetime" => "2026-03-20 15:59:00"
      }
    }

    quotes = with_mocked_batch_responses(provider, [[200, payload, payload.to_json]]) do
      provider.fetch_many(%w[AAPL NVDA MSFT])
    end

    assert_equal %w[AAPL NVDA MSFT], quotes.keys
    assert_equal "twelvedata", quotes["AAPL"][:provider]
    assert_equal false, quotes["AAPL"][:fallback_used]
    assert_equal "ok", quotes["AAPL"][:quote_quality]
    assert_kind_of Time, quotes["AAPL"][:as_of]
    assert_equal 3, quotes.values.map { |quote| quote[:price].to_f }.uniq.size
  end

  test "fetch returns a single symbol out of the batch path" do
    provider = MarketData::Providers::TwelveDataProvider.new(api_key: "test-key")
    payload = {
      "symbol" => "AAPL",
      "close" => "212.44",
      "high" => "213.70",
      "low" => "209.81",
      "volume" => "55234112",
      "datetime" => "2026-03-20 15:59:00"
    }

    quote = with_mocked_batch_responses(provider, [[200, payload, payload.to_json]]) { provider.fetch("AAPL") }

    assert_equal "AAPL", quote[:symbol]
    assert_equal 212.44, quote[:price].to_f
  end

  test "fetch_many handles partial failures and missing symbols cleanly" do
    provider = MarketData::Providers::TwelveDataProvider.new(api_key: "test-key")
    payload = {
      "AAPL" => {
        "symbol" => "AAPL",
        "close" => "212.44",
        "high" => "213.70",
        "low" => "209.81",
        "volume" => "55234112",
        "datetime" => "2026-03-20 15:59:00"
      },
      "BAD" => {
        "code" => 400,
        "message" => "invalid symbol"
      }
    }

    quotes = with_mocked_batch_responses(provider, [[200, payload, payload.to_json]]) do
      provider.fetch_many(%w[AAPL BAD MISSING])
    end

    assert_equal 212.44, quotes["AAPL"][:price].to_f
    assert_nil quotes["BAD"][:price]
    assert_equal true, quotes["BAD"][:fallback_used]
    assert_match "invalid symbol", quotes["BAD"][:error]
    assert_nil quotes["MISSING"][:price]
    assert_equal "missing_from_response", quotes["MISSING"][:error]
  end

  test "fetch_many sleeps and retries once on HTTP 429" do
    provider = MarketData::Providers::TwelveDataProvider.new(api_key: "test-key")
    payload = {
      "AAPL" => {
        "symbol" => "AAPL",
        "close" => "212.44",
        "high" => "213.70",
        "low" => "209.81",
        "volume" => "55234112",
        "datetime" => "2026-03-20 15:59:00"
      }
    }

    sleep_calls = []
    quotes = with_mocked_batch_responses(provider, [[429, { "code" => 429, "message" => "rate limit" }, '{"code":429}'], [200, payload, payload.to_json]]) do
      with_mocked_sleep(provider, sleep_calls) { provider.fetch_many(["AAPL"]) }
    end

    assert_equal [60], sleep_calls
    assert_equal 212.44, quotes["AAPL"][:price].to_f
  end

  test "fetch_many stops after one retry when 429 persists" do
    provider = MarketData::Providers::TwelveDataProvider.new(api_key: "test-key")
    sleep_calls = []

    quotes = with_mocked_batch_responses(provider, [[429, { "code" => 429, "message" => "rate limit" }, '{"code":429}'], [429, { "code" => 429, "message" => "rate limit" }, '{"code":429}']]) do
      with_mocked_sleep(provider, sleep_calls) { provider.fetch_many(%w[AAPL MSFT]) }
    end

    assert_equal [60], sleep_calls
    assert_equal true, quotes["AAPL"][:fallback_used]
    assert_match "rate limit", quotes["AAPL"][:error]
    assert_equal true, quotes["MSFT"][:fallback_used]
  end

  test "fetch_many treats twelve data credit exhaustion payload as rate limit" do
    provider = MarketData::Providers::TwelveDataProvider.new(api_key: "test-key")
    sleep_calls = []
    rate_limit_payload = {
      "code" => 429,
      "status" => "error",
      "message" => "You have run out of API credits for the current minute."
    }

    quotes = with_mocked_batch_responses(provider, [[200, rate_limit_payload, rate_limit_payload.to_json], [200, rate_limit_payload, rate_limit_payload.to_json]]) do
      with_mocked_sleep(provider, sleep_calls) { provider.fetch_many(["AAPL"]) }
    end

    assert_equal [60], sleep_calls
    assert_equal true, quotes["AAPL"][:fallback_used]
    assert_match "API credits", quotes["AAPL"][:error]
  end

  private

  def with_mocked_batch_responses(provider, responses)
    singleton = class << provider; self; end
    original_method = provider.method(:request_json_response)
    queue = responses.dup
    singleton.send(:define_method, :request_json_response) { |_url| queue.shift || responses.last }
    yield
  ensure
    singleton.send(:define_method, :request_json_response, original_method)
  end

  def with_mocked_sleep(provider, calls)
    singleton = class << provider; self; end
    original_method = provider.method(:sleep_for_rate_limit)
    singleton.send(:define_method, :sleep_for_rate_limit) do |seconds|
      calls << seconds
    end
    yield
  ensure
    singleton.send(:define_method, :sleep_for_rate_limit, original_method)
  end
end
