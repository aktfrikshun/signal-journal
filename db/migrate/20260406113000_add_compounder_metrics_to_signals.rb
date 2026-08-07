class AddCompounderMetricsToSignals < ActiveRecord::Migration[8.1]
  def change
    change_table :signal_recommendations, bulk: true do |t|
      t.decimal :dividend_growth_rate, precision: 8, scale: 2
      t.decimal :payout_ratio, precision: 8, scale: 2
      t.decimal :price_return_1y, precision: 8, scale: 2
      t.decimal :price_return_3y, precision: 8, scale: 2
      t.decimal :total_return_1y, precision: 8, scale: 2
      t.decimal :total_return_3y, precision: 8, scale: 2
    end

    change_table :signal_analyses, bulk: true do |t|
      t.decimal :trend_quality_score, precision: 8, scale: 2
      t.decimal :volatility_control_score, precision: 8, scale: 2
      t.decimal :pullback_quality_score, precision: 8, scale: 2
      t.decimal :valuation_extension_score, precision: 8, scale: 2
      t.decimal :dividend_quality_score, precision: 8, scale: 2
      t.decimal :dividend_yield, precision: 8, scale: 2
      t.decimal :dividend_growth_rate, precision: 8, scale: 2
      t.decimal :payout_ratio, precision: 8, scale: 2
      t.integer :years_of_dividend_growth
      t.decimal :price_return_1y, precision: 8, scale: 2
      t.decimal :price_return_3y, precision: 8, scale: 2
      t.decimal :total_return_1y, precision: 8, scale: 2
      t.decimal :total_return_3y, precision: 8, scale: 2
    end
  end
end
