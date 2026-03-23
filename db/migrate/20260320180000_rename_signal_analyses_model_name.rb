class RenameSignalAnalysesModelName < ActiveRecord::Migration[8.1]
  def change
    return unless table_exists?(:signal_analyses)
    return unless column_exists?(:signal_analyses, :model_name)

    rename_column :signal_analyses, :model_name, :ai_model_name
  end
end
