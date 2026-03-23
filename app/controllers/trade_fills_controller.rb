class TradeFillsController < ApplicationController
  before_action :set_trade
  before_action :set_trade_fill, only: :destroy

  def create
    @trade_fill = @trade.trade_fills.build(trade_fill_params)
    if @trade_fill.save
      redirect_to @trade, notice: "Trade fill created."
    else
      redirect_to @trade, alert: "Unable to create trade fill."
    end
  end

  def destroy
    @trade_fill.destroy
    redirect_to @trade, notice: "Trade fill deleted."
  end

  private

  def set_trade
    @trade = Trade.find(params[:trade_id])
  end

  def set_trade_fill
    @trade_fill = @trade.trade_fills.find(params[:id])
  end

  def trade_fill_params
    params.require(:trade_fill).permit(:fill_type, :filled_at, :quantity, :price)
  end
end
