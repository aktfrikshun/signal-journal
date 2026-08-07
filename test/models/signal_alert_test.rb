require "test_helper"

class SignalAlertTest < ActiveSupport::TestCase
  test "subject label prefers symbol and falls back to metadata context" do
    recommendation = SignalRecommendation.create!(
      symbol: "PWR",
      source: "ThemeWatch",
      recommendation_date: Date.current,
      status: "new"
    )
    analysis = SignalAnalysis.create!(
      signal_recommendation: recommendation,
      analysis_date: Date.current,
      source: "rules",
      recommendation: "watch",
      confidence: "high",
      deterministic_score: 70,
      ranking_score: 70,
      summary: "Worth watching",
      good_reasons: [].to_json,
      bad_reasons: [].to_json,
      what_to_watch: [].to_json,
      metadata: {}.to_json
    )

    assert_equal "PWR", SignalAlert.new(
      signal_analysis: analysis,
      alert_type: "entered_elite_tier",
      category: "ranking",
      message: "Moved higher",
      severity: "medium",
      triggered_at: Time.current,
      symbol: "PWR"
    ).subject_label

    assert_equal "grid_infrastructure", SignalAlert.new(
      signal_analysis: analysis,
      alert_type: "new_theme_cluster",
      category: "theme",
      message: "Theme expanded",
      severity: "medium",
      triggered_at: Time.current,
      metadata: { theme: "grid_infrastructure" }.to_json
    ).subject_label
  end
end
