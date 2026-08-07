require "test_helper"

class MarketData::Providers::TwelveDataDividendsProviderTest < ActiveSupport::TestCase
  test "fetch normalizes dividend rows" do
    provider = MarketData::Providers::TwelveDataDividendsProvider.new(api_key: "test-key")
    payload = {
      "dividends" => [
        { "ex_date" => "2025-03-01", "payment_date" => "2025-03-15", "amount" => "0.45", "frequency" => "quarterly" },
        { "ex_date" => "2025-06-01", "payment_date" => "2025-06-15", "amount" => "0.47", "frequency" => "quarterly" }
      ]
    }

    result = with_mocked_response(provider, [200, payload, payload.to_json]) do
      provider.fetch("NEE")
    end

    assert_equal "NEE", result[:symbol]
    assert_equal 2, result[:dividends].size
    assert_equal 0.45, result[:dividends].first[:amount]
    assert_equal Date.new(2025, 6, 1), result[:dividends].last[:ex_date]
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
