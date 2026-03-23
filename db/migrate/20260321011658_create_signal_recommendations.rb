class CreateSignalRecommendations < ActiveRecord::Migration[8.1]
  def change
    create_table :signal_recommendations do |t|
      t.string :symbol, null: false
      t.date :recommendation_date, null: false
      t.string :source, null: false
      t.string :signal_type
      t.string :status, null: false, default: "new"
      t.integer :entry_score
      t.decimal :win_rate, precision: 12, scale: 4
      t.decimal :analyst_upside, precision: 12, scale: 4
      t.decimal :chartinglens_entry_price, precision: 12, scale: 4
      t.decimal :target_price, precision: 12, scale: 4
      t.decimal :stop_loss_price, precision: 12, scale: 4
      t.decimal :support_price, precision: 12, scale: 4
      t.decimal :resistance_price, precision: 12, scale: 4
      t.integer :held_days
      t.text :signal_snapshot
      t.text :thesis
      t.text :ai_notes
      t.integer :personal_rating
      t.string :decision
      t.text :decision_notes
      t.datetime :first_seen_at
      t.decimal :last_price, precision: 12, scale: 4
      t.datetime :latest_price_at

      t.timestamps
    end

    add_index :signal_recommendations, :symbol
    add_index :signal_recommendations, :status
    add_index :signal_recommendations, [:symbol, :recommendation_date, :source], unique: true
  end
end
