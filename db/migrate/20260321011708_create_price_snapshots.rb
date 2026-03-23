class CreatePriceSnapshots < ActiveRecord::Migration[8.1]
  def change
    create_table :price_snapshots do |t|
      t.references :signal_recommendation, null: false, foreign_key: true
      t.string :symbol, null: false
      t.datetime :snapshot_at, null: false
      t.decimal :price, precision: 12, scale: 4, null: false
      t.decimal :day_high, precision: 12, scale: 4
      t.decimal :day_low, precision: 12, scale: 4
      t.bigint :volume

      t.timestamps
    end

    add_index :price_snapshots, [:symbol, :snapshot_at]
  end
end
