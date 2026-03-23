require "fileutils"

namespace :signals do
  desc "Write a JSON backup of signal recommendations to tmp/backups"
  task backup: :environment do
    payload = Signals::BackupExporter.export
    backup_dir = Rails.root.join("tmp", "backups")
    FileUtils.mkdir_p(backup_dir)

    file_path = backup_dir.join("signal_recommendations_backup_#{Time.current.strftime('%Y%m%d_%H%M%S')}.json")
    File.write(file_path, JSON.pretty_generate(payload))

    puts "Wrote signal backup to #{file_path}"
  end
end
