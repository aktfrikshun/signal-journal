class CreateSignalIntradayStates < ActiveRecord::Migration[8.0]
  def change
    create_table :signal_intraday_states do |t|
      t.references :signal_recommendation, null: false, foreign_key: true, index: { unique: true }
      t.references :signal_analysis, null: false, foreign_key: true
      t.string :symbol, null: false
      t.decimal :last_price, precision: 12, scale: 4
      t.datetime :last_checked_at, null: false
      t.string :last_entry_timing
      t.string :last_recommendation
      t.decimal :last_score, precision: 8, scale: 2
      t.string :last_alert_hash
      t.text :metadata

      t.timestamps
    end

    add_index :signal_intraday_states, :symbol
    add_index :signal_intraday_states, :last_checked_at
    add_index :signal_intraday_states, :last_alert_hash
    add_index :signal_intraday_states, [:signal_analysis_id, :last_checked_at]
  end
end
