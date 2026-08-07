class SystemNotificationsController < ApplicationController
  def index
    @inbox = Notifications::InboxQuery.call(filters: notification_filters)
  end

  def mark_read
    notification.mark_read!
    redirect_back fallback_location: dashboard_path, notice: "Notification marked as read."
  end

  def dismiss
    notification.dismiss!
    redirect_back fallback_location: dashboard_path, notice: "Notification dismissed."
  end

  private

  def notification_filters
    params.permit(:kind, :severity, :status, :symbol)
  end

  def notification
    @notification ||= SystemNotification.find(params[:id])
  end
end
