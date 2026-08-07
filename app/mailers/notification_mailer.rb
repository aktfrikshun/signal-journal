class NotificationMailer < ApplicationMailer
  def signal_notification(notification_id)
    @notification = SystemNotification.find(notification_id)
    @dashboard_url = dashboard_url
    @signal_url = signal_url_for(@notification)

    mail(
      to: ENV.fetch("NOTIFICATION_EMAIL_RECIPIENTS", "").split(",").map(&:strip).reject(&:blank?),
      subject: notification_subject(@notification)
    )
  end

  private

  def notification_subject(notification)
    prefix = notification.severity == "high" ? "[Signal Journal][High]" : "[Signal Journal]"
    subject = notification.symbol.present? ? "#{notification.symbol} - #{notification.title}" : notification.title
    "#{prefix} #{subject}"
  end

  def signal_url_for(notification)
    analysis_id = notification.metadata_json["signal_analysis_id"]
    analysis = SignalAnalysis.find_by(id: analysis_id)
    return unless analysis&.signal_recommendation

    signal_recommendation_url(analysis.signal_recommendation)
  end
end
