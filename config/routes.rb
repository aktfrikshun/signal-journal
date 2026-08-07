require "sidekiq/web"

Rails.application.routes.draw do
  get "up" => "rails/health#show", as: :rails_health_check

  sidekiq_app = if Rails.env.production? && ENV["SIDEKIQ_WEB_USERNAME"].present? && ENV["SIDEKIQ_WEB_PASSWORD"].present?
    Rack::Builder.new do
      use Rack::Auth::Basic, "Sidekiq" do |username, password|
        ActiveSupport::SecurityUtils.secure_compare(username, ENV.fetch("SIDEKIQ_WEB_USERNAME")) &
          ActiveSupport::SecurityUtils.secure_compare(password, ENV.fetch("SIDEKIQ_WEB_PASSWORD"))
      end
      run Sidekiq::Web
    end
  else
    Sidekiq::Web
  end

  root to: "dashboard#show"
  get "dashboard", to: "dashboard#show", as: :dashboard
  get "jobs/status", to: "job_status#index", as: :job_status
  post "jobs/status/refresh_recent_imports", to: "job_status#enqueue_recent_imports_refresh", as: :enqueue_recent_imports_refresh
  mount ActionCable.server => "/cable"
  mount sidekiq_app => "/admin/sidekiq", as: :sidekiq_web
  post "jobs/refresh_prices", to: "dashboard#enqueue_price_refresh", as: :enqueue_price_refresh
  post "jobs/refresh_compounders", to: "dashboard#enqueue_compounder_refresh", as: :enqueue_compounder_refresh
  post "jobs/market_pulse", to: "dashboard#enqueue_market_pulse", as: :enqueue_market_pulse
  resources :watchlists do
    member do
      post :refresh_prices
      post :analyze
      get :analysis
    end
  end
  resources :watchlist_memberships, only: [:create, :destroy]

  resources :system_notifications, only: [:index] do
    member do
      patch :mark_read
      patch :dismiss
    end
  end

  resources :signal_recommendations do
    collection do
      post :parse_signal
      post :batch_create_from_parse
      get :export_backup
    end
    member do
      patch :mark_buy
      patch :mark_watch
      patch :mark_skip
      post :fetch_latest_price
    end
  end

  resources :trades do
    member do
      patch :close_trade
    end
    resources :trade_fills, only: [:create, :destroy]
  end

  get "review", to: "review#index", as: :review
  get "review/missed_winners", to: "review#missed_winners", as: :review_missed_winners
  get "review/system_tuning", to: "review#system_tuning", as: :review_system_tuning
  get "analysis/today", to: "signal_analysis#today", as: :today_signal_analysis
  get "analysis/today/chloe_brief", to: "signal_analysis#chloe_brief", defaults: { brief: "today_breakout" }, as: :today_chloe_brief
  get "analysis/theme_chloe_brief", to: "signal_analysis#chloe_brief", as: :theme_chloe_brief
  get "analysis/compounders_chloe_brief", to: "signal_analysis#chloe_brief", defaults: { brief: "compounders" }, as: :compounders_chloe_brief
  get "analysis/dividend_power_demand_chloe_brief", to: "signal_analysis#chloe_brief", defaults: { brief: "dividend_power_demand" }, as: :dividend_power_demand_chloe_brief
  post "analysis/today/run", to: "signal_analysis#run_today", as: :run_today_signal_analysis
end
