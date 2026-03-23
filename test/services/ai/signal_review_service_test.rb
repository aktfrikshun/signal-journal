require "test_helper"

class Ai::SignalReviewServiceTest < ActiveSupport::TestCase
  test "returns deterministic results when ai is disabled or unconfigured" do
    original_enabled = ENV["ANALYSIS_AI_ENABLED"]
    original_api_key = ENV["OPENAI_API_KEY"]

    ENV["ANALYSIS_AI_ENABLED"] = "false"
    ENV["OPENAI_API_KEY"] = nil

    signals = [{
      signal_recommendation_id: 1,
      symbol: "NVDA",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 60,
      good_reasons: ["Strong entry score"],
      bad_reasons: [],
      what_to_watch: ["Watch resistance"],
      metadata: { missing_fields: [] }
    }]

    assert_equal signals, Ai::SignalReviewService.review(signals: signals)
  ensure
    ENV["ANALYSIS_AI_ENABLED"] = original_enabled
    ENV["OPENAI_API_KEY"] = original_api_key
  end
end
