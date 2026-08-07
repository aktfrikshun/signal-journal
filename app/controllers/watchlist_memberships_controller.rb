class WatchlistMembershipsController < ApplicationController
  before_action :set_watchlist, only: :create
  before_action :set_watchlist_membership, only: :destroy

  def create
    if membership_params[:signal_recommendation_id].blank? && membership_params[:symbol].blank?
      redirect_back fallback_location: @watchlist, alert: "Choose an existing signal or enter a symbol."
      return
    end

    signal = find_or_build_signal_recommendation
    membership = @watchlist.watchlist_memberships.build(signal_recommendation: signal)

    if signal.save && membership.save
      clear_auto_add_exclusion(@watchlist, signal.symbol)
      redirect_back fallback_location: @watchlist, notice: "#{signal.symbol} added to #{@watchlist.name}."
    else
      errors = (signal.errors.full_messages + membership.errors.full_messages).uniq.join(" ")
      redirect_back fallback_location: @watchlist, alert: errors.presence || "Could not add symbol to watchlist."
    end
  end

  def destroy
    watchlist = @watchlist_membership.watchlist
    symbol = @watchlist_membership.signal_recommendation.symbol
    remember_auto_add_exclusion(watchlist, symbol)
    @watchlist_membership.destroy
    redirect_back fallback_location: watchlist, notice: "#{symbol} removed from #{watchlist.name}."
  end

  private

  def set_watchlist
    @watchlist = Watchlist.find(membership_params[:watchlist_id])
  end

  def set_watchlist_membership
    @watchlist_membership = WatchlistMembership.find(params[:id])
  end

  def membership_params
    params.require(:watchlist_membership).permit(:watchlist_id, :signal_recommendation_id, :symbol)
  end

  def find_or_build_signal_recommendation
    return SignalRecommendation.find(membership_params[:signal_recommendation_id]) if membership_params[:signal_recommendation_id].present?

    symbol = membership_params[:symbol].to_s.upcase.strip
    SignalRecommendation.find_or_initialize_by(
      symbol: symbol,
      recommendation_date: Date.current,
      source: "Manual"
    ).tap do |signal|
      next unless signal.new_record?

      signal.assign_attributes(
        status: "watching",
        strategy_type: @watchlist.default_strategy_type,
        theme: @watchlist.theme.presence || "general",
        sub_theme: "unknown",
        thesis: @watchlist.description
      )
    end
  end

  def remember_auto_add_exclusion(watchlist, symbol)
    return unless watchlist.name == Watchlist::CHARTING_LENS_NAME

    watchlist.watchlist_symbol_exclusions.find_or_create_by!(symbol: symbol)
  end

  def clear_auto_add_exclusion(watchlist, symbol)
    return unless watchlist.name == Watchlist::CHARTING_LENS_NAME

    watchlist.watchlist_symbol_exclusions.where(symbol: symbol.to_s.upcase.strip).delete_all
  end
end
