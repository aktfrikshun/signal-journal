class CreateSystemHeartbeats < ActiveRecord::Migration[8.0]
  def change
    create_table :system_heartbeats do |t|
      t.string :key, null: false
      t.string :status, null: false, default: "idle"
      t.datetime :last_run_at
      t.datetime :last_success_at
      t.datetime :last_failure_at
      t.integer :failure_count, null: false, default: 0
      t.text :summary
      t.text :metadata

      t.timestamps
    end

    add_index :system_heartbeats, :key, unique: true
  end
end
