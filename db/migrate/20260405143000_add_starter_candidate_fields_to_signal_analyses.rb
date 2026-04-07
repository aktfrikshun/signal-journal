class AddStarterCandidateFieldsToSignalAnalyses < ActiveRecord::Migration[8.1]
  def change
    change_table :signal_analyses, bulk: true do |t|
      t.boolean :starter_candidate, null: false, default: false
      t.decimal :pre_breakout_score, precision: 8, scale: 2
      t.text :starter_candidate_reasons
      t.string :analysis_stage
    end

    add_index :signal_analyses, :starter_candidate
    add_index :signal_analyses, :analysis_stage
  end
end
