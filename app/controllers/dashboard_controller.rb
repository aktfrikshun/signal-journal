class DashboardController < ApplicationController
  def show
    @dashboard = Dashboard::OverviewPresenter.new(
      Dashboard::OverviewQuery.call(filters: dashboard_filters, queue_stats: sidekiq_queue_stats)
    )
  end

  def enqueue_price_refresh
    stale_symbols = MarketData::PriceRefreshService.stale_symbols(date: Date.current)

    if stale_symbols.empty?
      redirect_to root_path, notice: "No stale symbols need pricing updates right now."
      return
    end

    result = RefreshStalePricesJob.perform_later
    redirect_to root_path, notice: "Queued price refresh for #{stale_symbols.size} stale symbols (job #{result.job_id})."
  end

  def enqueue_compounder_refresh
    result = RefreshCompounderUniverseJob.perform_later(date: Date.current)
    redirect_to root_path, notice: "Queued compounder universe refresh and analysis (job #{result.job_id})."
  end

  def enqueue_market_pulse
    result = Signals::IntradayMonitorJob.perform_later(now: Time.current, force: true)
    redirect_to root_path, notice: "Queued market pulse refresh (job #{result.job_id})."
  end

  private

  def dashboard_filters
    params.permit(:analysis_date, :strategy_group, :strategy_type, :theme, :sub_theme, :recommendation, :tier, :entry_timing, :confidence, :source, :recent_alerts, :search)
  end

  def sidekiq_queue_stats
    require "sidekiq/api"

    stats = Sidekiq::Stats.new
    {
      processed: stats.processed,
      failed: stats.failed,
      queued: Sidekiq::Queue.new("default").size,
      scheduled: Sidekiq::ScheduledSet.new.size,
      retries: Sidekiq::RetrySet.new.size,
      dead: Sidekiq::DeadSet.new.size,
      workers: Sidekiq::Workers.new.size,
      processes: Sidekiq::ProcessSet.new.size
    }
  rescue StandardError => e
    Rails.logger.warn("DashboardController: unable to load Sidekiq stats error=#{e.message}")
    nil
  end
end
