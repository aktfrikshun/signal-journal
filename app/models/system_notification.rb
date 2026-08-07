class SystemNotification < ApplicationRecord
  SEVERITIES = %w[low medium high].freeze

  belongs_to :source, polymorphic: true, optional: true

  validates :kind, presence: true
  validates :title, presence: true
  validates :message, presence: true
  validates :severity, presence: true, inclusion: { in: SEVERITIES }
  validates :triggered_at, presence: true

  scope :recent, -> { order(triggered_at: :desc, created_at: :desc) }
  scope :active, -> { where(dismissed_at: nil) }
  scope :unread, -> { where(read_at: nil, dismissed_at: nil) }

  after_create_commit :broadcast_notification_update
  after_update_commit :broadcast_notification_update

  def metadata_json
    JSON.parse(metadata.presence || "{}")
  rescue JSON::ParserError
    {}
  end

  def read?
    read_at.present?
  end

  def dismissed?
    dismissed_at.present?
  end

  def mark_read!
    update!(read_at: Time.current) unless read?
  end

  def dismiss!
    update!(dismissed_at: Time.current)
  end

  def self.dashboard_scope(limit: 6)
    active.recent.limit(limit)
  end

  def self.index_scope
    active.recent
  end

  private

  def broadcast_notification_update
    broadcast_dashboard
    broadcast_index if read_at_previously_changed? || dismissed_at_previously_changed? || saved_change_to_id?
  end

  def broadcast_dashboard
    broadcast_replace_to(
      "system_notifications_dashboard",
      target: "dashboard_notifications_summary",
      partial: "system_notifications/dashboard_summary",
      locals: {
        notifications: self.class.dashboard_scope.to_a,
        unread_count: self.class.unread.count,
        alerts_today_count: SignalAlert.where("triggered_at >= ?", Time.current.beginning_of_day).count
      }
    )

    broadcast_replace_to(
      "system_notifications_dashboard",
      target: "dashboard_notifications_list",
      partial: "system_notifications/list",
      locals: {
        notifications: self.class.dashboard_scope.to_a,
        empty_message: "No recent notifications yet. The scheduler will populate this as the day evolves.",
        stream_context: :dashboard
      }
    )
  end

  def broadcast_index
    broadcast_replace_to(
      "system_notifications_index",
      target: "notifications_index_summary",
      partial: "system_notifications/index_summary",
      locals: { notifications: self.class.index_scope.to_a }
    )

    broadcast_replace_to(
      "system_notifications_index",
      target: "notifications_index_list",
      partial: "system_notifications/list",
      locals: {
        notifications: self.class.index_scope.to_a,
        empty_message: "No notifications match the current view.",
        stream_context: :index
      }
    )
  end
end
