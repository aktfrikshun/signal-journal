class SystemHeartbeat < ApplicationRecord
  STATUSES = %w[idle running ok failed closed_market disabled].freeze

  validates :key, presence: true, uniqueness: true
  validates :status, presence: true, inclusion: { in: STATUSES }

  scope :recent, -> { order(updated_at: :desc) }

  def self.for_key(key)
    find_or_initialize_by(key: key.to_s)
  end

  def self.record_run!(key, at: Time.current, summary: nil, metadata: {})
    beat = for_key(key)
    beat.update!(
      status: "running",
      last_run_at: at,
      summary: summary,
      metadata: metadata.to_json
    )
    beat
  end

  def self.record_success!(key, at: Time.current, status: "ok", summary: nil, metadata: {})
    beat = for_key(key)
    beat.update!(
      status: status,
      last_run_at: at,
      last_success_at: at,
      failure_count: 0,
      summary: summary,
      metadata: metadata.to_json
    )
    beat
  end

  def self.record_failure!(key, at: Time.current, summary:, metadata: {})
    beat = for_key(key)
    beat.assign_attributes(
      status: "failed",
      last_run_at: at,
      last_failure_at: at,
      failure_count: beat.failure_count.to_i + 1,
      summary: summary,
      metadata: metadata.to_json
    )
    beat.save!
    beat
  end

  def metadata_json
    JSON.parse(metadata.presence || "{}")
  rescue JSON::ParserError
    {}
  end
end
