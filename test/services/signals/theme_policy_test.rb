require "test_helper"

class Signals::ThemePolicyTest < ActiveSupport::TestCase
  def build_recommendation(attributes = {})
    SignalRecommendation.new(
      {
        symbol: "PWR",
        source: "ThemeWatch",
        recommendation_date: Date.current,
        status: "new",
        theme: "general",
        sub_theme: "unknown",
        asset_intensity_score: 0
      }.merge(attributes)
    )
  end

  test "strong alignment gets a meaningful additive boost" do
    recommendation = build_recommendation(
      theme: "grid_infrastructure",
      sub_theme: "transmission",
      asset_intensity_score: 2
    )

    assert_equal 35, Signals::ThemePolicy.score(recommendation)
  end

  test "weak asset ownership alignment is penalized" do
    recommendation = build_recommendation(
      theme: "asset_ownership",
      sub_theme: "software",
      asset_intensity_score: 0
    )

    assert_equal 10, Signals::ThemePolicy.score(recommendation)
  end

  test "neutral theme stays near zero" do
    recommendation = build_recommendation

    assert_equal 0, Signals::ThemePolicy.score(recommendation)
  end
end
