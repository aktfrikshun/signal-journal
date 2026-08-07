require "test_helper"

class Dashboard::TrapCategorizerTest < ActiveSupport::TestCase
  test "classifies suspect quote rows as data_quality" do
    result = Dashboard::TrapCategorizer.call(
      symbol: "ABC",
      quote_quality: "suspect",
      bad_reasons: ["Quote data may be unreliable"]
    )

    assert_equal "data_quality", result[:category]
  end

  test "classifies extended rows as late_entry" do
    result = Dashboard::TrapCategorizer.call(
      symbol: "ABC",
      entry_timing: "late",
      bad_reasons: ["Current price is too close to the target to justify a fresh Buy Now"]
    )

    assert_equal "late_entry", result[:category]
  end

  test "classifies weak history rows distinctly from weak edge" do
    result = Dashboard::TrapCategorizer.call(
      symbol: "ABC",
      bad_reasons: ["Historical win rate is weak (33.0%)"]
    )

    assert_equal "weak_history", result[:category]
  end
end
