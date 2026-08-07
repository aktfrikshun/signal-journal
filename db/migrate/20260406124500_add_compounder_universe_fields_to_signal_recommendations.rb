class AddCompounderUniverseFieldsToSignalRecommendations < ActiveRecord::Migration[8.1]
  def change
    change_table :signal_recommendations, bulk: true do |t|
      t.string :sector
      t.string :industry
      t.datetime :fundamentals_refreshed_at
      t.datetime :dividend_data_refreshed_at
    end

    add_index :signal_recommendations, :sector
    add_index :signal_recommendations, :industry
  end
end
