# This file should ensure the existence of records required to run the application in every environment (production,
# development, test). The code here should be idempotent so that it can be executed at any point in every environment.
# The data can then be loaded with the bin/rails db:seed command (or created alongside the database with db:setup).

# Clear existing sample data in safe order (children first)
PriceSnapshot.delete_all
TradeFill.delete_all
Trade.delete_all
SignalRecommendation.delete_all

# Signal Recommendations
recommendations_data = [
  {
    symbol: "PWR",
    source: "ThemeWatch",
    strategy_type: "trend_compounder",
    theme: "grid_infrastructure",
    sub_theme: "transmission",
    asset_intensity_score: 2,
    price_return_1y: 24.5,
    price_return_3y: 86.2,
    total_return_1y: 24.5,
    total_return_3y: 86.2,
    status: "new",
    decision: "watch",
    recommendation_date: Date.current,
    last_price: 305.20,
    latest_price_at: 20.minutes.ago,
    thesis: "Grid hardening and data-center power demand continue to expand capex for transmission-heavy names."
  },
  {
    symbol: "ETN",
    source: "Manual",
    strategy_type: "dividend_compounder",
    theme: "grid_infrastructure",
    sub_theme: "electrification",
    asset_intensity_score: 2,
    dividend_yield: 1.4,
    dividend_growth_years: 15,
    dividend_growth_rate: 9.1,
    payout_ratio: 48.0,
    price_return_1y: 31.8,
    price_return_3y: 98.4,
    total_return_1y: 33.2,
    total_return_3y: 102.6,
    status: "watching",
    decision: "watch",
    recommendation_date: Date.current,
    last_price: 331.60,
    latest_price_at: 30.minutes.ago,
    thesis: "Electrification, utility capex, and power-management exposure fit both trend and dividend compounder lenses."
  },
  {
    symbol: "CEG",
    source: "ThemeWatch",
    strategy_type: "trend_compounder",
    theme: "power_demand",
    sub_theme: "nuclear",
    asset_intensity_score: 3,
    price_return_1y: 42.7,
    price_return_3y: 158.3,
    total_return_1y: 42.7,
    total_return_3y: 158.3,
    status: "new",
    decision: nil,
    recommendation_date: Date.current,
    last_price: 228.90,
    latest_price_at: 25.minutes.ago,
    thesis: "Owned generation and nuclear exposure make this a core power-demand compounder watchlist name."
  },
  {
    symbol: "NEE",
    source: "Manual",
    strategy_type: "dividend_compounder",
    theme: "utility_scale_energy",
    sub_theme: "utility",
    asset_intensity_score: 3,
    dividend_yield: 2.9,
    dividend_growth_years: 29,
    dividend_growth_rate: 9.8,
    payout_ratio: 61.0,
    price_return_1y: 12.4,
    price_return_3y: 28.6,
    total_return_1y: 15.3,
    total_return_3y: 37.3,
    status: "watching",
    decision: "watch",
    recommendation_date: Date.current,
    last_price: 68.40,
    latest_price_at: 35.minutes.ago,
    thesis: "Utility-scale renewables plus regulated utility ownership fit the dividend compounder sleeve."
  },
  {
    symbol: "FSLR",
    source: "Manual",
    strategy_type: "trend_compounder",
    theme: "utility_scale_energy",
    sub_theme: "solar",
    asset_intensity_score: 2,
    price_return_1y: 18.1,
    price_return_3y: 44.9,
    total_return_1y: 18.1,
    total_return_3y: 44.9,
    status: "new",
    decision: nil,
    recommendation_date: Date.current,
    last_price: 188.10,
    latest_price_at: 15.minutes.ago,
    thesis: "Utility-scale manufacturing and project demand keep this relevant for both trend and theme-based work."
  },
  {
    symbol: "BIPC",
    source: "Manual",
    strategy_type: "dividend_compounder",
    theme: "asset_ownership",
    sub_theme: "infrastructure",
    asset_intensity_score: 3,
    dividend_yield: 4.6,
    dividend_growth_years: 6,
    dividend_growth_rate: 6.2,
    payout_ratio: 68.0,
    price_return_1y: 8.5,
    price_return_3y: 21.6,
    total_return_1y: 13.1,
    total_return_3y: 35.4,
    status: "watching",
    decision: "watch",
    recommendation_date: Date.current,
    last_price: 34.75,
    latest_price_at: 40.minutes.ago,
    thesis: "Owned infrastructure assets and contracted cash flows fit the asset-ownership sleeve."
  },
  {
    symbol: "NVDA",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "general",
    sub_theme: "software",
    asset_intensity_score: 0,
    status: "new",
    decision: "buy",
    recommendation_date: 2.days.ago,
    entry_score: 85,
    win_rate: 78.5,
    analyst_upside: 25.0,
    chartinglens_entry_price: 850.00,
    target_price: 1100.00,
    stop_loss_price: 780.00,
    support_price: 820.00,
    resistance_price: 950.00,
    last_price: 875.50,
    latest_price_at: 1.hour.ago,
    signal_snapshot: "Strong momentum with earnings beat. Technicals showing bullish patterns.",
    thesis: "AI chip demand driving growth. Multiple expansion expected.",
    ai_notes: "Sentiment analysis shows positive institutional interest."
  },
  {
    symbol: "AAPL",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "general",
    sub_theme: "software",
    asset_intensity_score: 0,
    status: "watching",
    decision: "buy",
    recommendation_date: 5.days.ago,
    entry_score: 72,
    win_rate: 82.1,
    analyst_upside: 15.0,
    chartinglens_entry_price: 175.00,
    target_price: 200.00,
    stop_loss_price: 165.00,
    support_price: 170.00,
    resistance_price: 185.00,
    last_price: 178.25,
    latest_price_at: 30.minutes.ago,
    signal_snapshot: "Post-earnings consolidation. Services growth accelerating.",
    thesis: "Services revenue growth and potential AI integration driving value."
  },
  {
    symbol: "MRVL",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "robotics_watchlist",
    sub_theme: "software",
    asset_intensity_score: 1,
    status: "acted_on",
    decision: "buy",
    recommendation_date: 1.week.ago,
    entry_score: 90,
    win_rate: 75.8,
    analyst_upside: 35.0,
    chartinglens_entry_price: 65.00,
    target_price: 85.00,
    stop_loss_price: 58.00,
    support_price: 62.00,
    resistance_price: 72.00,
    last_price: 71.80,
    latest_price_at: 15.minutes.ago,
    signal_snapshot: "Data center recovery accelerating. AI/ML chip demand strong.",
    thesis: "Positioned well for cloud/AI infrastructure boom."
  },
  {
    symbol: "MSFT",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "general",
    sub_theme: "software",
    asset_intensity_score: 0,
    status: "acted_on",
    decision: "buy",
    recommendation_date: 2.weeks.ago,
    entry_score: 88,
    win_rate: 79.2,
    analyst_upside: 20.0,
    chartinglens_entry_price: 380.00,
    target_price: 450.00,
    stop_loss_price: 360.00,
    support_price: 375.00,
    resistance_price: 400.00,
    last_price: 412.75,
    latest_price_at: 45.minutes.ago,
    signal_snapshot: "Cloud growth remains robust. AI integration progressing well.",
    thesis: "Dominant position in cloud computing and AI platforms."
  },
  {
    symbol: "AMZN",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "general",
    sub_theme: "software",
    asset_intensity_score: 1,
    status: "skipped",
    decision: "skip",
    recommendation_date: 3.days.ago,
    entry_score: 45,
    win_rate: 68.9,
    analyst_upside: 8.0,
    chartinglens_entry_price: 155.00,
    target_price: 170.00,
    stop_loss_price: 145.00,
    support_price: 150.00,
    resistance_price: 165.00,
    last_price: 158.90,
    latest_price_at: 2.hours.ago,
    signal_snapshot: "Mixed signals with regulatory concerns. Valuation stretched.",
    decision_notes: "Too much regulatory risk and competition in core businesses."
  },
  {
    symbol: "TSLA",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "storage",
    sub_theme: "storage",
    asset_intensity_score: 2,
    status: "watching",
    decision: "watch",
    recommendation_date: 4.days.ago,
    entry_score: 55,
    win_rate: 71.4,
    analyst_upside: 12.0,
    chartinglens_entry_price: 195.00,
    target_price: 220.00,
    stop_loss_price: 175.00,
    support_price: 185.00,
    resistance_price: 210.00,
    last_price: 198.50,
    latest_price_at: 1.hour.ago,
    signal_snapshot: "EV market share stable but competition increasing.",
    thesis: "Energy transition leader but execution risks remain."
  },
  {
    symbol: "META",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "general",
    sub_theme: "software",
    asset_intensity_score: 0,
    status: "expired",
    decision: "buy",
    recommendation_date: 6.weeks.ago,
    entry_score: 78,
    win_rate: 76.3,
    analyst_upside: 18.0,
    chartinglens_entry_price: 485.00,
    target_price: 550.00,
    stop_loss_price: 460.00,
    support_price: 475.00,
    resistance_price: 510.00,
    last_price: 492.30,
    latest_price_at: 3.hours.ago,
    signal_snapshot: "Ad revenue recovery slower than expected. Metaverse investments weighing.",
    decision_notes: "Expired due to time decay and lack of clear catalysts."
  },
  {
    symbol: "AMD",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "general",
    sub_theme: "software",
    asset_intensity_score: 0,
    status: "closed",
    decision: "buy",
    recommendation_date: 3.weeks.ago,
    entry_score: 82,
    win_rate: 74.7,
    analyst_upside: 22.0,
    chartinglens_entry_price: 155.00,
    target_price: 185.00,
    stop_loss_price: 140.00,
    support_price: 148.00,
    resistance_price: 168.00,
    last_price: 172.45,
    latest_price_at: 20.minutes.ago,
    signal_snapshot: "Strong execution in Ryzen and EPYC. Data center demand robust.",
    thesis: "Competitive positioning vs Intel improving across segments."
  },
  {
    symbol: "GOOGL",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "general",
    sub_theme: "software",
    asset_intensity_score: 0,
    status: "new",
    decision: nil,
    recommendation_date: 1.day.ago,
    entry_score: 68,
    win_rate: 80.5,
    analyst_upside: 14.0,
    chartinglens_entry_price: 140.00,
    target_price: 160.00,
    stop_loss_price: 132.00,
    support_price: 135.00,
    resistance_price: 150.00,
    last_price: 142.80,
    latest_price_at: 10.minutes.ago,
    signal_snapshot: "Cloud growth accelerating. AI initiatives gaining traction.",
    ai_notes: "Strong AI positioning with Gemini and cloud infrastructure."
  },
  {
    symbol: "NFLX",
    source: "ChartingLens",
    strategy_type: "breakout_trade",
    theme: "general",
    sub_theme: "software",
    asset_intensity_score: 0,
    status: "acted_on",
    decision: "buy",
    recommendation_date: 1.week.ago,
    entry_score: 76,
    win_rate: 73.2,
    analyst_upside: 16.0,
    chartinglens_entry_price: 580.00,
    target_price: 650.00,
    stop_loss_price: 550.00,
    support_price: 570.00,
    resistance_price: 610.00,
    last_price: 595.75,
    latest_price_at: 5.minutes.ago,
    signal_snapshot: "Content costs stabilizing. International growth strong.",
    thesis: "Streaming market leader with improving margins."
  }
]

recommendations = recommendations_data.map do |data|
  SignalRecommendation.find_or_create_by!(symbol: data[:symbol]) do |rec|
    rec.assign_attributes(data)
  end
end

# Create trades for some acted_on recommendations
trades_data = [
  {
    signal_recommendation: recommendations.find { |r| r.symbol == "MRVL" },
    entry_price: 65.50,
    state: "open"
  },
  {
    signal_recommendation: recommendations.find { |r| r.symbol == "MSFT" },
    entry_price: 382.25,
    state: "closed"
  },
  {
    signal_recommendation: recommendations.find { |r| r.symbol == "AMD" },
    entry_price: 156.80,
    state: "closed"
  },
  {
    signal_recommendation: recommendations.find { |r| r.symbol == "NFLX" },
    entry_price: 582.90,
    state: "open"
  }
]

trades = trades_data.map do |data|
  Trade.find_or_create_by!(
    signal_recommendation: data[:signal_recommendation],
    entry_price: data[:entry_price]
  ) do |trade|
    trade.state = data[:state]
  end
end

# Create trade fills
fills_data = [
  # MRVL open trade - partial fills
  { trade: trades[0], fill_type: "buy", quantity: 50, price: 65.25, filled_at: 6.days.ago },
  { trade: trades[0], fill_type: "buy", quantity: 25, price: 65.75, filled_at: 5.days.ago },

  # MSFT closed trade - full position
  { trade: trades[1], fill_type: "buy", quantity: 100, price: 382.25, filled_at: 13.days.ago },
  { trade: trades[1], fill_type: "sell", quantity: 100, price: 412.75, filled_at: 2.days.ago },

  # AMD closed trade - single fill
  { trade: trades[2], fill_type: "buy", quantity: 75, price: 156.80, filled_at: 20.days.ago },
  { trade: trades[2], fill_type: "sell", quantity: 75, price: 172.45, filled_at: 5.days.ago },

  # NFLX open trade - multiple fills
  { trade: trades[3], fill_type: "buy", quantity: 30, price: 581.50, filled_at: 6.days.ago },
  { trade: trades[3], fill_type: "buy", quantity: 20, price: 584.25, filled_at: 5.days.ago },
  { trade: trades[3], fill_type: "buy", quantity: 15, price: 583.90, filled_at: 4.days.ago }
]

fills_data.each do |data|
  TradeFill.find_or_create_by!(
    trade: data[:trade],
    fill_type: data[:fill_type],
    quantity: data[:quantity],
    price: data[:price],
    filled_at: data[:filled_at]
  )
end

# Create price snapshots
snapshots_data = [
  { signal_recommendation: recommendations.find { |r| r.symbol == "PWR" }, symbol: "PWR", snapshot_at: 2.days.ago, price: 298.10 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "PWR" }, symbol: "PWR", snapshot_at: 20.minutes.ago, price: 305.20 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "ETN" }, symbol: "ETN", snapshot_at: 2.days.ago, price: 326.40 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "ETN" }, symbol: "ETN", snapshot_at: 30.minutes.ago, price: 331.60 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "CEG" }, symbol: "CEG", snapshot_at: 2.days.ago, price: 220.10 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "CEG" }, symbol: "CEG", snapshot_at: 25.minutes.ago, price: 228.90 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "NEE" }, symbol: "NEE", snapshot_at: 2.days.ago, price: 67.80 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "NEE" }, symbol: "NEE", snapshot_at: 35.minutes.ago, price: 68.40 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "FSLR" }, symbol: "FSLR", snapshot_at: 2.days.ago, price: 182.40 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "FSLR" }, symbol: "FSLR", snapshot_at: 15.minutes.ago, price: 188.10 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "BIPC" }, symbol: "BIPC", snapshot_at: 2.days.ago, price: 34.10 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "BIPC" }, symbol: "BIPC", snapshot_at: 40.minutes.ago, price: 34.75 },

  # AAPL - multiple snapshots
  { signal_recommendation: recommendations.find { |r| r.symbol == "AAPL" }, symbol: "AAPL", snapshot_at: 5.days.ago, price: 172.50 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "AAPL" }, symbol: "AAPL", snapshot_at: 4.days.ago, price: 175.25 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "AAPL" }, symbol: "AAPL", snapshot_at: 3.days.ago, price: 177.80 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "AAPL" }, symbol: "AAPL", snapshot_at: 30.minutes.ago, price: 178.25 },

  # NVDA - recent snapshots
  { signal_recommendation: recommendations.find { |r| r.symbol == "NVDA" }, symbol: "NVDA", snapshot_at: 2.days.ago, price: 860.00 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "NVDA" }, symbol: "NVDA", snapshot_at: 1.hour.ago, price: 875.50 },

  # MRVL - for open trade
  { signal_recommendation: recommendations.find { |r| r.symbol == "MRVL" }, symbol: "MRVL", snapshot_at: 1.week.ago, price: 64.80 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "MRVL" }, symbol: "MRVL", snapshot_at: 5.days.ago, price: 68.25 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "MRVL" }, symbol: "MRVL", snapshot_at: 15.minutes.ago, price: 71.80 },

  # MSFT - for closed trade
  { signal_recommendation: recommendations.find { |r| r.symbol == "MSFT" }, symbol: "MSFT", snapshot_at: 2.weeks.ago, price: 378.90 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "MSFT" }, symbol: "MSFT", snapshot_at: 1.week.ago, price: 385.50 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "MSFT" }, symbol: "MSFT", snapshot_at: 45.minutes.ago, price: 412.75 },

  # TSLA - watching
  { signal_recommendation: recommendations.find { |r| r.symbol == "TSLA" }, symbol: "TSLA", snapshot_at: 4.days.ago, price: 192.75 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "TSLA" }, symbol: "TSLA", snapshot_at: 1.hour.ago, price: 198.50 },

  # AMD - closed
  { signal_recommendation: recommendations.find { |r| r.symbol == "AMD" }, symbol: "AMD", snapshot_at: 3.weeks.ago, price: 152.30 },
  { signal_recommendation: recommendations.find { |r| r.symbol == "AMD" }, symbol: "AMD", snapshot_at: 20.minutes.ago, price: 172.45 }
]

snapshots_data.each do |data|
  PriceSnapshot.find_or_create_by!(
    signal_recommendation: data[:signal_recommendation],
    symbol: data[:symbol],
    snapshot_at: data[:snapshot_at],
    price: data[:price]
  )
end

puts "Seeded #{SignalRecommendation.count} SignalRecommendations"
puts "Seeded #{Trade.count} Trades"
puts "Seeded #{TradeFill.count} TradeFills"
puts "Seeded #{PriceSnapshot.count} PriceSnapshots"
