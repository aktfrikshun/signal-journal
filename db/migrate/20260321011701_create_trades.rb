class CreateTrades < ActiveRecord::Migration[8.1]
  def change
    create_table :trades do |t|
      t.references :signal_recommendation, null: false, foreign_key: true
      t.string :broker
      t.datetime :opened_at
      t.datetime :closed_at
      t.decimal :entry_price, precision: 12, scale: 4
      t.decimal :initial_quantity, precision: 12, scale: 4
      t.decimal :stop_price, precision: 12, scale: 4
      t.decimal :target_price, precision: 12, scale: 4
      t.decimal :exit_price, precision: 12, scale: 4
      t.decimal :exit_quantity, precision: 12, scale: 4
      t.string :exit_reason
      t.decimal :result_amount, precision: 12, scale: 4
      t.decimal :result_percent, precision: 12, scale: 4
      t.text :notes
      t.string :state, null: false, default: "open"

      t.timestamps
    end
  end
end
