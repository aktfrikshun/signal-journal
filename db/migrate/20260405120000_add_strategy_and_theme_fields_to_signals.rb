class AddStrategyAndThemeFieldsToSignals < ActiveRecord::Migration[8.1]
  def change
    change_table :signal_recommendations, bulk: true do |t|
      t.string :strategy_type
      t.string :theme
      t.string :sub_theme
      t.integer :asset_intensity_score
      t.decimal :dividend_yield, precision: 8, scale: 2
      t.integer :dividend_growth_years
      t.integer :compounder_score
      t.integer :breakout_trade_score
      t.integer :theme_alignment_score
    end

    add_index :signal_recommendations, :strategy_type
    add_index :signal_recommendations, :theme
    add_index :signal_recommendations, [:strategy_type, :theme]

    change_table :signal_analyses, bulk: true do |t|
      t.string :strategy_type
      t.string :theme
      t.decimal :theme_alignment_score, precision: 8, scale: 2
      t.decimal :compounder_score, precision: 8, scale: 2
    end

    add_index :signal_analyses, :strategy_type
    add_index :signal_analyses, :theme
  end
end
