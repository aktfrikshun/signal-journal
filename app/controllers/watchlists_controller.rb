class WatchlistsController < ApplicationController
  before_action :set_watchlist, only: %i[show edit update destroy refresh_prices analyze analysis]

  def index
    @watchlists = Watchlist.ordered.includes(:signal_recommendations)
    @watchlist_summaries = @watchlists.index_with do |watchlist|
      Watchlists::AnalysisQuery.call(watchlist: watchlist)
    end
  end

  def show
    @analysis_result = Watchlists::AnalysisQuery.call(watchlist: @watchlist)
  end

  def new
    @watchlist = Watchlist.new(active: true, strategy_mode: "mixed")
  end

  def create
    @watchlist = Watchlist.new(watchlist_params)
    if @watchlist.save
      redirect_to @watchlist, notice: "Watchlist created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @watchlist.update(watchlist_params)
      redirect_to @watchlist, notice: "Watchlist updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    if @watchlist.protected_from_deletion?
      redirect_to watchlists_path, alert: "System watchlists cannot be deleted."
    else
      @watchlist.destroy
      redirect_to watchlists_path, notice: "Watchlist deleted."
    end
  end

  def refresh_prices
    symbols = @watchlist.signals_scope.pluck(:symbol)
    if symbols.empty?
      redirect_to @watchlist, alert: "This watchlist has no symbols to refresh."
      return
    end

    result = MarketData::PriceRefreshService.refresh_symbols(symbols)
    @watchlist.update!(last_price_refresh_at: Time.current) if result[:updated_symbols].positive?

    redirect_to @watchlist, notice: "Refreshed #{result[:updated_symbols]} price#{'s' unless result[:updated_symbols] == 1} across #{@watchlist.name}."
  end

  def analyze
    result = Watchlists::AnalysisRunner.call(watchlist: @watchlist, analysis_date: Date.current)
    redirect_to analysis_watchlist_path(@watchlist), notice: "Analyzed #{result.signals_count} watchlist symbol#{'s' unless result.signals_count == 1}."
  end

  def analysis
    @analysis_result = Watchlists::AnalysisQuery.call(watchlist: @watchlist, filters: analysis_filters)
  end

  private

  def set_watchlist
    @watchlist = Watchlist.find(params[:id])
  end

  def watchlist_params
    params.require(:watchlist).permit(:name, :description, :active, :strategy_mode, :theme)
  end

  def analysis_filters
    params.permit(:analysis_date, :recommendation, :quote_quality, :strategy_type)
  end
end
