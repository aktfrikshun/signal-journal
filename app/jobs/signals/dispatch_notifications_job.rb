module Signals
  class DispatchNotificationsJob < ApplicationJob
    queue_as :default

    def perform(alert_ids: [], notification_ids: [])
      alerts = SignalAlert.where(id: Array(alert_ids))
      notifications = Notifications::Publisher.publish_alerts!(alerts: alerts)
      notifications += SystemNotification.where(id: Array(notification_ids)).to_a if notification_ids.present?
      notifications.uniq!

      email_result = Notifications::EmailDispatcher.dispatch!(notifications: notifications)

      SystemHeartbeat.record_success!(
        "notification_dispatch",
        at: Time.current,
        summary: "Dispatched #{notifications.size} notifications",
        metadata: email_result.merge(notification_ids: notifications.map(&:id))
      )

      {
        notifications_created: notifications.size,
        emails_sent: email_result[:sent]
      }
    rescue StandardError => e
      SystemHeartbeat.record_failure!(
        "notification_dispatch",
        at: Time.current,
        summary: "Notification dispatch failed: #{e.message}",
        metadata: { error_class: e.class.name }
      )
      raise
    end
  end
end
