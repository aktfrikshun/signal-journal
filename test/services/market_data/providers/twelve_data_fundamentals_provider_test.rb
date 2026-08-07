require "test_helper"

class MarketData::Providers::TwelveDataFundamentalsProviderTest < ActiveSupport::TestCase
  test "fetch_profile normalizes sector and industry" do
    provider = MarketData::Providers::TwelveDataFundamentalsProvider.new(api_key: "test-key")
    payload = {
      "name" => "NextEra Energy",
      "sector" => "Utilities",
      "industry" => "Regulated Electric",
      "exchange" => "NYSE",
      "currency" => "USD",
      "country" => "United States"
    }

    result = with_mocked_response(provider, [200, payload, payload.to_json]) do
      provider.fetch_profile("NEE")
    end

    assert_equal "NEE", result[:symbol]
    assert_equal "Utilities", result[:sector]
    assert_equal "Regulated Electric", result[:industry]
  end

  test "fetch_statistics normalizes payout ratio and dividend yield" do
    provider = MarketData::Providers::TwelveDataFundamentalsProvider.new(api_key: "test-key")
    payload = {
      "statistics" => {
        "payout_ratio" => "58.4",
        "dividend_yield" => "2.9"
      }
    }

    result = with_mocked_response(provider, [200, payload, payload.to_json]) do
      provider.fetch_statistics("NEE")
    end

    assert_equal 58.4, result[:payout_ratio]
    assert_equal 2.9, result[:dividend_yield]
  end

  private

  def with_mocked_response(provider, response)
    singleton = class << provider; self; end
    original_method = provider.method(:request_json_response)
    singleton.send(:define_method, :request_json_response) { |_url| response }
    yield
  ensure
    singleton.send(:define_method, :request_json_response, original_method)
  end
end
