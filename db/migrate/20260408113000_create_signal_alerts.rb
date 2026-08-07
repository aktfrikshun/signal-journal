class CreateSignalAlerts < ActiveRecord::Migration[8.0]
  def change
    create_table :signal_alerts do |t|
      t.string :symbol
      t.string :alert_type, null: false
      t.string :category, null: false
      t.text :message, null: false
      t.text :metadata
      t.string :severity, null: false
      t.datetime :triggered_at, null: false
      t.references :signal_analysis, null: false, foreign_key: true
      t.references :previous_signal_analysis, null: true, foreign_key: { to_table: :signal_analyses }
      t.datetime :acknowledged_at
      t.datetime :dismissed_at

      t.timestamps
    end

    add_index :signal_alerts, :triggered_at
    add_index :signal_alerts, [:symbol, :alert_type, :triggered_at]
    add_index :signal_alerts, [:category, :triggered_at]
  end
end
