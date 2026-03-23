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
  mount sidekiq_app => "/admin/sidekiq", as: :sidekiq_web
  post "jobs/refresh_prices", to: "dashboard#enqueue_price_refresh", as: :enqueue_price_refresh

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
  get "analysis/today", to: "signal_analysis#today", as: :today_signal_analysis
  get "analysis/today/chloe_brief", to: "signal_analysis#chloe_brief", as: :today_chloe_brief
  post "analysis/today/run", to: "signal_analysis#run_today", as: :run_today_signal_analysis
end
