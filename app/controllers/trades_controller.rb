class TradesController < ApplicationController
  before_action :set_trade, only: %i[show edit update destroy close_trade]

  def index
    @trades = Trade.includes(:signal_recommendation).order(opened_at: :desc)
  end

  def show
    @trade_fills = @trade.trade_fills.order(filled_at: :asc)
  end

  def new
    @trade = Trade.new
  end

  def create
    @trade = Trade.new(trade_params)
    if @trade.save
      redirect_to @trade, notice: "Trade created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @trade.update(trade_params)
      redirect_to @trade, notice: "Trade updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @trade.destroy
    redirect_to trades_path, notice: "Trade deleted."
  end

  def close_trade
    @trade.update(state: "closed", closed_at: Time.current)
    redirect_to @trade, notice: "Trade closed."
  end

  private

  def set_trade
    @trade = Trade.find(params[:id])
  end

  def trade_params
    params.require(:trade).permit(
      :signal_recommendation_id,
      :broker,
      :opened_at,
      :closed_at,
      :entry_price,
      :initial_quantity,
      :stop_price,
      :target_price,
      :exit_price,
      :exit_quantity,
      :exit_reason,
      :result_amount,
      :result_percent,
      :notes,
      :state
    )
  end
end
