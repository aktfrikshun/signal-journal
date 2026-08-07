Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/1") }

  config.on(:startup) do
    Signals::IntradayMonitorJob.schedule_next_run!
  rescue StandardError => e
    Rails.logger.warn("Intraday monitor startup scheduling failed error=#{e.message}")
  end
end

Sidekiq.configure_client do |config|
  config.redis = { url: ENV.fetch("REDIS_URL", "redis://localhost:6379/1") }
end
