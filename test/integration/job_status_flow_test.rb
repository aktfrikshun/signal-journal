require "test_helper"

class JobStatusFlowTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    SystemHeartbeat.delete_all
    WatchlistMembership.delete_all
    Watchlist.delete_all
    SignalRecommendation.delete_all
    clear_enqueued_jobs
  end

  test "job status page shows last run and processed symbol counts" do
    SystemHeartbeat.record_success!(
      "price_refresh",
      at: Time.current,
      summary: "Updated 12 symbols",
      metadata: { updated_symbols: 12 }
    )
    SystemHeartbeat.record_success!(
      "analysis_refresh",
      at: Time.current,
      summary: "Analyzed 12 symbols",
      metadata: { analyzed_count: 12, alerts_generated: 3 }
    )

    get job_status_path

    assert_response :success
    assert_match "Job Status", response.body
    assert_match "Recurring Job Health", response.body
    assert_match "Next Scheduled Run", response.body
    assert_match "Price refresh", response.body
    assert_match "Analysis refresh", response.body
    assert_match "Updated 12 symbols", response.body
    assert_match "Analyzed 12 symbols", response.body
    assert_match ">12<", response.body
  end

  test "job status page shows watchlist contribution breakdown for the last market pulse" do
    focus = Watchlist.create!(name: "Focus", active: true)
    quiet = Watchlist.create!(name: "Quiet", active: true)
    member = SignalRecommendation.create!(symbol: "PWR", source: "ChartingLens", recommendation_date: Date.current, status: "new")
    missed = SignalRecommendation.create!(symbol: "ETN", source: "ChartingLens", recommendation_date: Date.current, status: "new")
    quiet_member = SignalRecommendation.create!(symbol: "NEE", source: "Manual", recommendation_date: Date.current, status: "new")
    focus.watchlist_memberships.create!(signal_recommendation: member)
    focus.watchlist_memberships.create!(signal_recommendation: missed)
    quiet.watchlist_memberships.create!(signal_recommendation: quiet_member)

    SystemHeartbeat.record_success!(
      "market_pulse",
      at: Time.current,
      summary: "Pulse ok",
      metadata: { monitored_symbols: ["PWR"], monitored_count: 1 }
    )

    get job_status_path

    assert_response :success
    assert_match "Last Market Pulse Watchlist Breakdown", response.body
    assert_match "Focus", response.body
    assert_match "Quiet", response.body
    assert_match "PWR", response.body
    assert_match "None in last pulse", response.body
    assert_match ">1<", response.body
    assert_match ">2<", response.body
  end

  test "job status page can enqueue a forced recent imports refresh" do
    watchlist = Watchlist.create!(name: "Focus", active: true)
    signal = SignalRecommendation.create!(symbol: "PWR", source: "ChartingLens", recommendation_date: Date.current, status: "new", created_at: 1.hour.ago)
    watchlist.watchlist_memberships.create!(signal_recommendation: signal)

    assert_enqueued_with(job: Signals::RefreshRecentImportsJob) do
      post enqueue_recent_imports_refresh_path
    end

    assert_redirected_to job_status_path
    follow_redirect!
    assert_match "Queued recent imports refresh", response.body
  end
end
