require "test_helper"

class SignalRecommendationsBackupFlowTest < ActionDispatch::IntegrationTest
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  test "exports signal recommendations backup as json" do
    signal = SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      last_price: 87.91
    )

    SignalAnalysis.create!(
      signal_recommendation: signal,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "medium",
      deterministic_score: 58,
      ranking_score: 58,
      summary: "Worth watching",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: {}.to_json
    )

    get export_backup_signal_recommendations_path(format: :json)

    assert_response :success
    assert_equal "application/json", response.media_type

    payload = JSON.parse(response.body)
    assert_equal 1, payload["signal_count"]
    assert_equal "MRVL", payload.fetch("signals").first.fetch("symbol")
    assert_equal "watch", payload.fetch("signals").first.fetch("latest_analysis").fetch("recommendation")
  end
end
