require "test_helper"

class RefreshStalePricesJobTest < ActiveJob::TestCase
  include ActiveJob::TestHelper

  setup do
    clear_enqueued_jobs
    clear_performed_jobs
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  test "enqueues staggered batch jobs for stale symbols" do
    10.times do |index|
      SignalRecommendation.create!(
        symbol: "SYM#{index}",
        source: "ChartingLens",
        recommendation_date: Date.current - index,
        status: "new"
      )
    end

    result = RefreshStalePricesJob.perform_now(batch_size: 4, spacing_minutes: 2)

    assert_equal 10, result[:stale_symbol_count]
    assert_equal 3, result[:batches_enqueued]

    jobs = enqueued_jobs.select { |job| job[:job] == RefreshStalePricesBatchJob }
    assert_equal 3, jobs.size

    assert_equal %w[SYM0 SYM1 SYM2 SYM3], jobs[0][:args].first["symbols"]
    assert_equal %w[SYM4 SYM5 SYM6 SYM7], jobs[1][:args].first["symbols"]
    assert_equal %w[SYM8 SYM9], jobs[2][:args].first["symbols"]

    assert_in_delta 2.minutes.from_now.to_f, jobs[1][:at], 2
    assert_in_delta 4.minutes.from_now.to_f, jobs[2][:at], 2
  end
end
