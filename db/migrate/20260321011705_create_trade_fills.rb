class CreateTradeFills < ActiveRecord::Migration[8.1]
  def change
    create_table :trade_fills do |t|
      t.references :trade, null: false, foreign_key: true
      t.string :fill_type
      t.datetime :filled_at
      t.decimal :quantity, precision: 12, scale: 4
      t.decimal :price, precision: 12, scale: 4

      t.timestamps
    end
  end
end
