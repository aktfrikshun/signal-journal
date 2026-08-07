require "test_helper"

class SignalRecommendationsBatchImportTest < ActionDispatch::IntegrationTest
  setup do
    WatchlistMembership.delete_all
    Watchlist.delete_all
    SignalRecommendation.delete_all
  end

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

    watchlist = Watchlist.find_by!(name: "ChartingLens")
    assert watchlist.system_managed?
    assert_equal ["BULK1", "BULK2"], watchlist.signal_recommendations.order(:symbol).pluck(:symbol)
  end

  test "batch create ignores parsed fields not supported by the current model shape" do
    SignalRecommendation.where(symbol: ["SAFE1"]).delete_all

    assert_difference("SignalRecommendation.count", 1) do
      post batch_create_from_parse_signal_recommendations_path, params: {
        parsed_signals: {
          "0" => {
            save: "1",
            symbol: "SAFE1",
            recommendation_date: Date.current.to_s,
            source: "ChartingLens",
            status: "new",
            entry_score: "82",
            dividend_growth_rate: "8.5",
            unsupported_future_field: "ignored"
          }
        }
      }
    end

    assert_redirected_to signal_recommendations_path
    assert_equal ["SAFE1"], SignalRecommendation.where(symbol: "SAFE1").pluck(:symbol)
  end

  test "re-importing a ChartingLens signal reuses the watchlist membership while it remains on the watchlist" do
    post batch_create_from_parse_signal_recommendations_path, params: {
      parsed_signals: {
        "0" => {
          save: "1",
          symbol: "REUSE1",
          recommendation_date: Date.current.to_s,
          source: "ChartingLens",
          status: "new",
          entry_score: "82"
        }
      }
    }

    signal = SignalRecommendation.find_by!(symbol: "REUSE1", source: "ChartingLens")
    watchlist = Watchlist.find_by!(name: "ChartingLens")
    assert_equal 1, WatchlistMembership.where(watchlist: watchlist, signal_recommendation: signal).count

    assert_no_difference("WatchlistMembership.count") do
      post batch_create_from_parse_signal_recommendations_path, params: {
        parsed_signals: {
          "0" => {
            save: "1",
            symbol: "REUSE1",
            recommendation_date: Date.current.to_s,
            source: "ChartingLens",
            status: "new",
            entry_score: "84"
          }
        }
      }
    end

    assert_equal 1, WatchlistMembership.where(watchlist: watchlist, signal_recommendation: signal.reload).count
  end

  test "removed ChartingLens symbols are not auto-readded on later imports" do
    post batch_create_from_parse_signal_recommendations_path, params: {
      parsed_signals: {
        "0" => {
          save: "1",
          symbol: "OPTOUT1",
          recommendation_date: Date.current.to_s,
          source: "ChartingLens",
          status: "new",
          entry_score: "82"
        }
      }
    }

    watchlist = Watchlist.find_by!(name: "ChartingLens")
    signal = SignalRecommendation.find_by!(symbol: "OPTOUT1", source: "ChartingLens")
    membership = WatchlistMembership.find_by!(watchlist: watchlist, signal_recommendation: signal)

    delete watchlist_membership_path(membership)

    assert_nil WatchlistMembership.find_by(watchlist: watchlist, signal_recommendation: signal)
    assert watchlist.watchlist_symbol_exclusions.exists?(symbol: "OPTOUT1")

    assert_no_difference("WatchlistMembership.count") do
      post batch_create_from_parse_signal_recommendations_path, params: {
        parsed_signals: {
          "0" => {
            save: "1",
            symbol: "OPTOUT1",
            recommendation_date: (Date.current + 1.day).to_s,
            source: "ChartingLens",
            status: "new",
            entry_score: "85"
          }
        }
      }
    end

    new_signal = SignalRecommendation.find_by!(symbol: "OPTOUT1", recommendation_date: Date.current + 1.day, source: "ChartingLens")
    assert_nil WatchlistMembership.find_by(watchlist: watchlist, signal_recommendation: new_signal)
  end
end
