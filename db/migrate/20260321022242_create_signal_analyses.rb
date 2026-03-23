class CreateSignalAnalyses < ActiveRecord::Migration[8.1]
  def change
    create_table :signal_analyses do |t|
      t.references :signal_recommendation, null: false, foreign_key: true
      t.date :analysis_date, null: false
      t.string :source, null: false
      t.string :ai_model_name
      t.string :recommendation
      t.string :confidence
      t.decimal :ranking_score, precision: 8, scale: 2
      t.decimal :deterministic_score, precision: 8, scale: 2
      t.decimal :reward_risk_ratio, precision: 8, scale: 2
      t.decimal :paper_return_pct, precision: 8, scale: 2
      t.text :summary
      t.text :good_reasons
      t.text :bad_reasons
      t.text :what_to_watch
      t.text :raw_response
      t.text :metadata

      t.timestamps
    end

    add_index :signal_analyses, :analysis_date
    add_index :signal_analyses, [:signal_recommendation_id, :analysis_date, :source], unique: true, name: 'index_signal_analyses_unique'
  end
end
