class SignalRecommendationsController < ApplicationController
  before_action :set_signal_recommendation, only: %i[show edit update destroy mark_buy mark_watch mark_skip fetch_latest_price]

  def index
    @signal_recommendations = SignalRecommendation.order(recommendation_date: :desc, created_at: :desc)

    if params[:status].present?
      @signal_recommendations = @signal_recommendations.where(status: params[:status])
    end
    if params[:decision].present?
      @signal_recommendations = @signal_recommendations.where(decision: params[:decision])
    end
    if params[:strategy_type].present?
      @signal_recommendations = @signal_recommendations.where(strategy_type: params[:strategy_type])
    end
    if params[:strategy_group].present?
      @signal_recommendations = @signal_recommendations.by_strategy_group(params[:strategy_group])
    end
    if params[:theme].present?
      @signal_recommendations = @signal_recommendations.where(theme: params[:theme])
    end
    if params[:source].present?
      @signal_recommendations = @signal_recommendations.where(source: params[:source])
    end
    if params[:symbol].present?
      @signal_recommendations = @signal_recommendations.where("symbol ILIKE ?", "%#{params[:symbol].strip}%")
    end
    if params[:recommendation_date].present?
      @signal_recommendations = @signal_recommendations.where(recommendation_date: params[:recommendation_date])
    end
  end

  def export_backup
    payload = Signals::BackupExporter.export

    send_data(
      JSON.pretty_generate(payload),
      type: "application/json",
      disposition: "attachment",
      filename: "signal_recommendations_backup_#{Date.current.iso8601}.json"
    )
  end

  def show
    @trade = @signal_recommendation.trade
    @price_snapshots = @signal_recommendation.price_snapshots.order(snapshot_at: :desc).limit(10)
  end

  def new
    @signal_recommendation = SignalRecommendation.new(recommendation_date: Date.current)
  end

  def parse_signal
    raw_text = parse_signal_snapshot_text
    @parsed_signals = Signals::ChartingLensParser.parse(raw_text)

    if @parsed_signals.empty?
      flash.now[:warning] = "No signals could be parsed from the text. Please check the format."
      @signal_recommendation = SignalRecommendation.new(recommendation_date: Date.current)
      render :new
      return
    end

    if @parsed_signals.size == 1
      # Single signal - use existing flow
      @signal_recommendation = SignalRecommendation.new(
        recommendation_date: Date.current,
        signal_snapshot: raw_text,
        source: "ChartingLens",
        strategy_type: "breakout_trade"
      )
      @signal_recommendation.assign_attributes(sanitized_signal_attributes(@parsed_signals.first))

      parsed_fields = @parsed_signals.first.keys.map(&:to_s).join(", ")
      flash.now[:notice] = "Parsed fields: #{parsed_fields}"
      render :new
    else
      # Multiple signals - show batch review
      @parsed_signals.each do |signal|
        # Set defaults for batch review
        signal[:recommendation_date] ||= Date.current
        signal[:source] ||= "ChartingLens"
        signal[:strategy_type] ||= "breakout_trade"
        signal[:theme] ||= "general"
        signal[:sub_theme] ||= "unknown"
        signal[:status] ||= "new"
        signal[:save] = true # Default to save
      end
      render :batch_review
    end
  end

  def batch_create_from_parse
    parsed_signals = normalize_parsed_signals(params[:parsed_signals])

    created_count = 0
    updated_count = 0
    skipped_count = 0
    failed_count = 0

    parsed_signals.each do |signal_params|
      unless ActiveModel::Type::Boolean.new.cast(signal_params[:save]) && signal_params[:symbol].present?
        skipped_count += 1
        next
      end

      safe_attributes = sanitized_signal_attributes(signal_params)

      # Find existing or create new
      existing = SignalRecommendation.find_by(
        symbol: safe_attributes[:symbol],
        recommendation_date: safe_attributes[:recommendation_date],
        source: safe_attributes[:source]
      )

      if existing
        existing.assign_attributes(safe_attributes)
        if existing.save
          updated_count += 1
        else
          failed_count += 1
        end
      else
        recommendation = SignalRecommendation.new(safe_attributes)
        if recommendation.save
          created_count += 1
        else
          failed_count += 1
        end
      end
    end

    flash[:success] = "Processed #{parsed_signals.size} signals: #{created_count} created, #{updated_count} updated, #{skipped_count} skipped, #{failed_count} failed"
    redirect_to signal_recommendations_path
  end

  def create
    @signal_recommendation = SignalRecommendation.new(signal_recommendation_params)
    if @signal_recommendation.save
      redirect_to @signal_recommendation, notice: "Signal recommendation created."
    else
      render :new, status: :unprocessable_entity
    end
  end

  def edit
  end

  def update
    if @signal_recommendation.update(signal_recommendation_params)
      redirect_to @signal_recommendation, notice: "Signal recommendation updated."
    else
      render :edit, status: :unprocessable_entity
    end
  end

  def destroy
    @signal_recommendation.destroy
    redirect_to signal_recommendations_path, notice: "Signal recommendation deleted."
  end

  def mark_buy
    @signal_recommendation.update!(status: "acted_on", decision: "buy")
    redirect_to @signal_recommendation, notice: "Marked as buy."
  end

  def mark_watch
    @signal_recommendation.update!(status: "watching", decision: "watch")
    redirect_to @signal_recommendation, notice: "Marked as watching."
  end

  def mark_skip
    @signal_recommendation.update!(status: "skipped", decision: "skip")
    redirect_to @signal_recommendation, notice: "Marked as skipped."
  end

  def fetch_latest_price
    result = MarketData::PriceRefreshService.refresh_symbol(@signal_recommendation.symbol)
    if result[:updated_symbols].positive?
      redirect_back fallback_location: signal_recommendation_path(@signal_recommendation), notice: "Fetched latest pricing for #{@signal_recommendation.symbol}."
    else
      error_message = result[:quote_results].map { |quote| quote[:error] }.compact.uniq.join(" ")
      redirect_back fallback_location: signal_recommendation_path(@signal_recommendation), alert: "Could not fetch latest pricing for #{@signal_recommendation.symbol}. #{error_message}".strip
    end
  end

  private

  def set_signal_recommendation
    @signal_recommendation = SignalRecommendation.find(params[:id])
  end

  def signal_recommendation_params
    params.require(:signal_recommendation).permit(
      :symbol,
      :recommendation_date,
      :source,
      :signal_type,
      :strategy_type,
      :theme,
      :sub_theme,
      :asset_intensity_score,
      :dividend_yield,
      :dividend_growth_years,
      :dividend_growth_rate,
      :payout_ratio,
      :price_return_1y,
      :price_return_3y,
      :total_return_1y,
      :total_return_3y,
      :compounder_score,
      :breakout_trade_score,
      :theme_alignment_score,
      :status,
      :entry_score,
      :win_rate,
      :analyst_upside,
      :chartinglens_entry_price,
      :target_price,
      :stop_loss_price,
      :support_price,
      :resistance_price,
      :held_days,
      :signal_snapshot,
      :thesis,
      :ai_notes,
      :personal_rating,
      :decision,
      :decision_notes,
      :first_seen_at,
      :last_price,
      :latest_price_at
    )
  end

  def normalize_parsed_signals(raw_params)
    case raw_params
    when ActionController::Parameters
      raw_params.to_unsafe_h.values
    when Hash
      raw_params.values
    when Array
      raw_params
    else
      []
    end.map do |signal|
      signal.is_a?(ActionController::Parameters) ? signal.to_unsafe_h.with_indifferent_access : signal.with_indifferent_access
    end
  end

  def sanitized_signal_attributes(signal_params)
    signal_params
      .except(:save)
      .with_indifferent_access
      .slice(*SignalRecommendation.attribute_names.map(&:to_sym))
  end

  def parse_signal_snapshot_text
    [
      params[:signal_snapshot],
      params.dig(:signal_recommendation, :signal_snapshot),
      params.dig(:form, :signal_snapshot)
    ].find(&:present?).to_s.strip
  end
end
