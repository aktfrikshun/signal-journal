module Notifications
  class EmailDispatcher
    EMAIL_WORTHY_KINDS = %w[
      breakout_confirmed
      entered_elite_tier
      pullback_to_optimal_entry
      support_violation
      scheduler_failure
      market_pulse_failure
    ].freeze

    DEFAULT_COOLDOWN_MINUTES = 60

    def self.dispatch!(notifications:)
      new(notifications: notifications).dispatch!
    end

    def initialize(notifications:)
      @notifications = Array(notifications).compact
    end

    def dispatch!
      return { attempted: 0, sent: 0, skipped: 0, provider: provider_name } unless email_enabled?

      sent = 0
      skipped = 0

      @notifications.each do |notification|
        if should_email?(notification)
          NotificationMailer.signal_notification(notification.id).deliver_now
          notification.update!(emailed_at: Time.current)
          sent += 1
        else
          skipped += 1
        end
      end

      {
        attempted: @notifications.size,
        sent: sent,
        skipped: skipped,
        provider: provider_name
      }
    end

    private

    def should_email?(notification)
      return false unless notification.severity.in?(%w[medium high])
      return false unless EMAIL_WORTHY_KINDS.include?(notification.kind)
      return false if notification.emailed_at.present? && notification.emailed_at >= cooldown_window_start

      !SystemNotification.where(kind: notification.kind, symbol: notification.symbol)
        .where.not(id: notification.id)
        .where("emailed_at >= ?", cooldown_window_start)
        .exists?
    end

    def cooldown_window_start
      cooldown_minutes.minutes.ago
    end

    def cooldown_minutes
      ENV.fetch("NOTIFICATION_EMAIL_COOLDOWN_MINUTES", DEFAULT_COOLDOWN_MINUTES).to_i
    end

    def email_enabled?
      ActiveModel::Type::Boolean.new.cast(ENV.fetch("NOTIFICATION_EMAIL_ENABLED", "false")) &&
        recipients.any?
    end

    def recipients
      ENV.fetch("NOTIFICATION_EMAIL_RECIPIENTS", "").split(",").map(&:strip).reject(&:blank?)
    end

    def provider_name
      ENV.fetch("NOTIFICATION_EMAIL_PROVIDER", "action_mailer")
    end
  end
end
