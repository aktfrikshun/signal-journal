require "test_helper"

class SignalRecommendationsBatchImportTest < ActionDispatch::IntegrationTest
  test "parse signal renders batch form with correctly named fields" do
    html = ApplicationController.render(
      template: "signal_recommendations/batch_review",
      assigns: {
        parsed_signals: [
          { symbol: "BULK1", recommendation_date: Date.current, source: "ChartingLens", status: "new", save: true },
          { symbol: "BULK2", recommendation_date: Date.current, source: "ChartingLens", status: "new", save: true }
        ]
      }
    )

    assert_includes html, 'name="parsed_signals[0][symbol]"'
    assert_includes html, 'name="parsed_signals[1][symbol]"'
    assert_includes html, 'name="parsed_signals[0][save]"'
  end

  test "batch create saves hashed parsed signals from the review form" do
    SignalRecommendation.where(symbol: ["BULK1", "BULK2"]).delete_all

    assert_difference("SignalRecommendation.count", 2) do
      post batch_create_from_parse_signal_recommendations_path, params: {
        parsed_signals: {
          "0" => {
            save: "1",
            symbol: "BULK1",
            recommendation_date: Date.current.to_s,
            source: "ChartingLens",
            status: "new",
            entry_score: "82",
            chartinglens_entry_price: "100",
            target_price: "120",
            stop_loss_price: "94"
          },
          "1" => {
            save: "1",
            symbol: "BULK2",
            recommendation_date: Date.current.to_s,
            source: "ChartingLens",
            status: "new",
            entry_score: "78",
            chartinglens_entry_price: "50",
            target_price: "59",
            stop_loss_price: "47"
          }
        }
      }
    end

    assert_redirected_to signal_recommendations_path
    assert_equal ["BULK1", "BULK2"], SignalRecommendation.where(symbol: ["BULK1", "BULK2"]).order(:symbol).pluck(:symbol)
  end
end
