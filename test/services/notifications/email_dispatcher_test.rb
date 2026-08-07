require "test_helper"

class Notifications::EmailDispatcherTest < ActiveSupport::TestCase
  setup do
    SystemNotification.delete_all
    ActionMailer::Base.deliveries.clear
    @old_enabled = ENV["NOTIFICATION_EMAIL_ENABLED"]
    @old_recipients = ENV["NOTIFICATION_EMAIL_RECIPIENTS"]
    @old_provider = ENV["NOTIFICATION_EMAIL_PROVIDER"]
    ENV["NOTIFICATION_EMAIL_ENABLED"] = "true"
    ENV["NOTIFICATION_EMAIL_RECIPIENTS"] = "alerts@example.com"
    ENV["NOTIFICATION_EMAIL_PROVIDER"] = "postmark"
  end

  teardown do
    ENV["NOTIFICATION_EMAIL_ENABLED"] = @old_enabled
    ENV["NOTIFICATION_EMAIL_RECIPIENTS"] = @old_recipients
    ENV["NOTIFICATION_EMAIL_PROVIDER"] = @old_provider
  end

  test "sends email for medium and high worthy notifications and suppresses duplicates" do
    first = SystemNotification.create!(
      kind: "breakout_confirmed",
      title: "Breakout Confirmed",
      message: "EXE moved into Buy Now.",
      severity: "high",
      symbol: "EXE",
      triggered_at: Time.current
    )

    result = Notifications::EmailDispatcher.dispatch!(notifications: [first])

    assert_equal 1, result[:sent]
    assert_equal "postmark", result[:provider]
    assert_equal 1, ActionMailer::Base.deliveries.size
    assert first.reload.emailed_at.present?

    duplicate = SystemNotification.create!(
      kind: "breakout_confirmed",
      title: "Breakout Confirmed",
      message: "EXE moved into Buy Now again.",
      severity: "high",
      symbol: "EXE",
      triggered_at: Time.current
    )

    duplicate_result = Notifications::EmailDispatcher.dispatch!(notifications: [duplicate])

    assert_equal 0, duplicate_result[:sent]
    assert_equal 1, duplicate_result[:skipped]
    assert_equal 1, ActionMailer::Base.deliveries.size
  end
end
