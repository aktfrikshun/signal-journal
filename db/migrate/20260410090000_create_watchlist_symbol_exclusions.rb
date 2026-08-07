class CreateWatchlistSymbolExclusions < ActiveRecord::Migration[8.0]
  def change
    create_table :watchlist_symbol_exclusions do |t|
      t.references :watchlist, null: false, foreign_key: true
      t.string :symbol, null: false

      t.timestamps
    end

    add_index :watchlist_symbol_exclusions, [:watchlist_id, :symbol], unique: true, name: "index_watchlist_symbol_exclusions_unique"
    add_index :watchlist_symbol_exclusions, :symbol
  end
end
