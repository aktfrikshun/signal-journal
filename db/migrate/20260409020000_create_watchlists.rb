class CreateWatchlists < ActiveRecord::Migration[8.1]
  def change
    create_table :watchlists do |t|
      t.string :name, null: false
      t.text :description
      t.boolean :active, null: false, default: true
      t.string :strategy_mode
      t.string :theme
      t.boolean :system_managed, null: false, default: false
      t.datetime :last_price_refresh_at
      t.datetime :last_analysis_run_at

      t.timestamps
    end

    add_index :watchlists, :name
    add_index :watchlists, :active
    add_index :watchlists, :strategy_mode
    add_index :watchlists, :theme
  end
end
