require "test_helper"

class RefreshStalePricesBatchJobTest < ActiveJob::TestCase
  setup do
    PriceSnapshot.delete_all
    SignalAnalysis.delete_all
    Trade.delete_all
    SignalRecommendation.delete_all
  end

  test "refreshes only still-stale symbols in the batch" do
    watchlist = Watchlist.create!(name: "Focus", active: true)
    stale_rec = SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
    fresh_rec = SignalRecommendation.create!(
      symbol: "NVDA",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new",
      last_price: 120.0,
      latest_price_at: Time.current
    )
    watchlist.watchlist_memberships.create!(signal_recommendation: stale_rec)
    watchlist.watchlist_memberships.create!(signal_recommendation: fresh_rec)

    quote_fetcher_singleton = class << MarketData::QuoteFetcher; self; end
    original_fetch_many = MarketData::QuoteFetcher.method(:fetch_many)
    captured_symbols = []

    quote_fetcher_singleton.define_method(:fetch_many) do |symbols, provider_override: nil|
      captured_symbols << symbols
      {
        "MRVL" => {
          symbol: "MRVL",
          price: 87.91,
          day_high: 88.2,
          day_low: 86.7,
          volume: 123_456,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: false,
          quote_quality: "ok",
          warnings: []
        }
      }
    end

    result = RefreshStalePricesBatchJob.perform_now(symbols: %w[MRVL NVDA], date: Date.current)

    assert_equal [%w[MRVL]], captured_symbols
    assert_equal 1, result[:updated_symbols]
    assert_equal 1, PriceSnapshot.count
    assert_equal "MRVL", PriceSnapshot.last.symbol
    stale_rec.reload
    fresh_rec.reload
    assert_equal 87.91, stale_rec.last_price.to_f
    assert_equal 120.0, fresh_rec.last_price.to_f
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
  end

  test "re-enqueues only rate-limited symbols for another attempt" do
    watchlist = Watchlist.create!(name: "Focus", active: true)
    signal_one = SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
    signal_two = SignalRecommendation.create!(
      symbol: "NVDA",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
    watchlist.watchlist_memberships.create!(signal_recommendation: signal_one)
    watchlist.watchlist_memberships.create!(signal_recommendation: signal_two)

    quote_fetcher_singleton = class << MarketData::QuoteFetcher; self; end
    original_fetch_many = MarketData::QuoteFetcher.method(:fetch_many)

    quote_fetcher_singleton.define_method(:fetch_many) do |symbols, provider_override: nil|
      {
        "MRVL" => {
          symbol: "MRVL",
          price: nil,
          day_high: nil,
          day_low: nil,
          volume: nil,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: true,
          quote_quality: "fallback",
          error: "Twelve Data rate limit persisted after retry: current limit reached",
          warnings: []
        },
        "NVDA" => {
          symbol: "NVDA",
          price: 900.12,
          day_high: 905.0,
          day_low: 890.0,
          volume: 123_456,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: false,
          quote_quality: "ok",
          warnings: []
        }
      }.slice(*symbols)
    end

    freeze_time do
      RefreshStalePricesBatchJob.perform_now(symbols: %w[MRVL NVDA], date: Date.current)

      retry_job = enqueued_jobs.find { |job| job[:job] == RefreshStalePricesBatchJob }
      assert_not_nil retry_job
      retry_args = retry_job[:args].first.with_indifferent_access
      assert_equal ["MRVL"], retry_args[:symbols]
      assert_equal({"_aj_serialized" => "ActiveJob::Serializers::DateSerializer", "value" => Date.current.iso8601}, retry_args[:date])
      assert_equal 1, retry_args[:rate_limit_retry_attempt]
      assert_in_delta RefreshStalePricesBatchJob::RATE_LIMIT_RETRY_WAIT.from_now.to_f, retry_job[:at], 1.0
    end
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
  end

  test "does not re-enqueue once the rate limit retry cap is reached" do
    watchlist = Watchlist.create!(name: "Focus", active: true)
    signal = SignalRecommendation.create!(
      symbol: "MRVL",
      source: "ChartingLens",
      recommendation_date: Date.current,
      status: "new"
    )
    watchlist.watchlist_memberships.create!(signal_recommendation: signal)

    quote_fetcher_singleton = class << MarketData::QuoteFetcher; self; end
    original_fetch_many = MarketData::QuoteFetcher.method(:fetch_many)

    quote_fetcher_singleton.define_method(:fetch_many) do |symbols, provider_override: nil|
      {
        "MRVL" => {
          symbol: "MRVL",
          price: nil,
          day_high: nil,
          day_low: nil,
          volume: nil,
          as_of: Time.current,
          provider: "twelvedata",
          fallback_used: true,
          quote_quality: "fallback",
          error: "HTTP 429: rate limit",
          warnings: []
        }
      }.slice(*symbols)
    end

    assert_no_enqueued_jobs only: RefreshStalePricesBatchJob do
      RefreshStalePricesBatchJob.perform_now(
        symbols: %w[MRVL],
        date: Date.current,
        rate_limit_retry_attempt: RefreshStalePricesBatchJob::MAX_RATE_LIMIT_RETRIES
      )
    end
  ensure
    quote_fetcher_singleton.define_method(:fetch_many, original_fetch_many)
  end
end
