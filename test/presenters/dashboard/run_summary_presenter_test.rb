require "test_helper"
require "ostruct"

class Dashboard::RunSummaryPresenterTest < ActiveSupport::TestCase
  test "treats starter candidates as the story when elite and strong are absent" do
    presenter = Dashboard::RunSummaryPresenter.new(
      top_opportunities: [],
      starter_candidates: [OpenStruct.new(symbol: "ETN"), OpenStruct.new(symbol: "CEG")],
      tactical_trade_setups: { confirmed_breakouts: [] },
      compounder_leaders: { trend: [], dividend: [], theme_watchlist: [] },
      categorized_traps: [{ trap_category: "weak_edge" }, { trap_category: "late_entry" }],
      excluded_incomplete_count: 3
    )

    assert presenter.watchful_mode?
    assert_match "starter candidates", presenter.summary_line
    assert_match "No confirmed breakouts or compounder leaders surfaced", presenter.summary_line
  end
end
