class AddReadinessFieldsToSignalAnalyses < ActiveRecord::Migration[8.1]
  def change
    change_table :signal_analyses, bulk: true do |t|
      t.decimal :momentum_score, precision: 8, scale: 2
      t.decimal :breakout_score, precision: 8, scale: 2
      t.boolean :buy_now_eligible, default: false, null: false
      t.text :momentum_notes
      t.text :breakout_notes
    end
  end
end
