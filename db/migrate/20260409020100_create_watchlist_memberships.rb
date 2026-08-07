class CreateWatchlistMemberships < ActiveRecord::Migration[8.1]
  def change
    create_table :watchlist_memberships do |t|
      t.references :watchlist, null: false, foreign_key: true
      t.references :signal_recommendation, null: false, foreign_key: true

      t.timestamps
    end

    add_index :watchlist_memberships, [:watchlist_id, :signal_recommendation_id], unique: true, name: "index_watchlist_memberships_unique"
  end
end
