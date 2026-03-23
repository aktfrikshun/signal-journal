class AddQuoteMetadataToPriceSnapshots < ActiveRecord::Migration[8.1]
  def change
    add_column :price_snapshots, :provider, :string
    add_column :price_snapshots, :fallback_used, :boolean, default: false, null: false
    add_column :price_snapshots, :quote_quality, :string
  end
end
