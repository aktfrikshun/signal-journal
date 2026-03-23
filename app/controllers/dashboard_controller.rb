class DashboardController < ApplicationController
  def show
    @active_recommendations_count = SignalRecommendation.active.count
    @open_trades_count = Trade.state_open.count
    @todays_recommendations_count = SignalRecommendation.for_recommendation_date(Date.current).count
    @todays_trades_count = Trade.where(created_at: Date.today.all_day).count
    @todays_analysis_counts = SignalAnalysis.for_date(Date.current).group(:recommendation).count

    @status_counts = SignalRecommendation.group(:status).count
    @decision_counts = SignalRecommendation.group(:decision).count

    @latest_recommendations = SignalRecommendation.order(created_at: :desc).limit(5)
    @latest_trades = Trade.includes(:signal_recommendation).order(created_at: :desc).limit(5)
    @recent_price_updates = PriceSnapshot.includes(:signal_recommendation).order(created_at: :desc).limit(10)
    @last_price_refresh_at = PriceSnapshot.maximum(:created_at)
    @stale_symbols_remaining = MarketData::PriceRefreshService.stale_symbol_scope(date: Date.current).distinct.count(:symbol)
    @queue_stats = sidekiq_queue_stats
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

  private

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
