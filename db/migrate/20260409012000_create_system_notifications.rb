class CreateSystemNotifications < ActiveRecord::Migration[8.0]
  def change
    create_table :system_notifications do |t|
      t.string :kind, null: false
      t.string :title, null: false
      t.text :message, null: false
      t.string :severity, null: false, default: "low"
      t.string :symbol
      t.text :metadata
      t.datetime :triggered_at, null: false
      t.datetime :read_at
      t.datetime :dismissed_at
      t.datetime :emailed_at
      t.references :source, polymorphic: true, null: true

      t.timestamps
    end

    add_index :system_notifications, :triggered_at
    add_index :system_notifications, [:kind, :symbol, :triggered_at]
  end
end
