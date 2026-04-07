class AddEntryTimingToSignalAnalyses < ActiveRecord::Migration[8.0]
  def change
    add_column :signal_analyses, :entry_timing, :string
    add_index :signal_analyses, :entry_timing
  end
end
