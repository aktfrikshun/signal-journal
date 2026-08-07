require "test_helper"

class SystemNotificationTest < ActiveSupport::TestCase

  setup do
    SystemNotification.delete_all
  end

  test "mark_read and dismiss update lifecycle fields" do
    notification = SystemNotification.create!(
      kind: "starter_candidate_detected",
      title: "Starter Candidate",
      message: "EXE became interesting.",
      severity: "medium",
      triggered_at: Time.current
    )

    notification.mark_read!
    notification.dismiss!
    notification.reload

    assert notification.read?
    assert notification.dismissed?
  end

  test "creating a notification updates the dashboard scope safely" do
    notification = SystemNotification.create!(
      kind: "breakout_confirmed",
      title: "Breakout Confirmed",
      message: "EXE moved into Buy Now.",
      severity: "high",
      symbol: "EXE",
      triggered_at: Time.current
    )

    assert_includes SystemNotification.dashboard_scope.to_a, notification
  end
end
