require "test_helper"

class SystemNotificationsFlowTest < ActionDispatch::IntegrationTest
  setup do
    SystemNotification.delete_all
  end

  test "index renders notifications and supports filtering" do
    SystemNotification.create!(
      kind: "breakout_confirmed",
      title: "Breakout Confirmed",
      message: "EXE moved into Buy Now.",
      severity: "high",
      symbol: "EXE",
      triggered_at: Time.current
    )
    SystemNotification.create!(
      kind: "starter_candidate_detected",
      title: "Starter Candidate",
      message: "ETN needs stalking.",
      severity: "medium",
      symbol: "ETN",
      triggered_at: Time.current
    )

    get system_notifications_path

    assert_response :success
    assert_match "Notification Inbox", response.body
    assert_match "EXE moved into Buy Now.", response.body
    assert_match "ETN needs stalking.", response.body
    assert_match "turbo-cable-stream-source", response.body

    get system_notifications_path(severity: "high")

    assert_response :success
    assert_match "EXE moved into Buy Now.", response.body
    refute_match "ETN needs stalking.", response.body
  end

  test "mark read and dismiss update notification lifecycle" do
    notification = SystemNotification.create!(
      kind: "breakout_confirmed",
      title: "Breakout Confirmed",
      message: "EXE moved into Buy Now.",
      severity: "high",
      symbol: "EXE",
      triggered_at: Time.current
    )

    patch mark_read_system_notification_path(notification)
    assert_redirected_to dashboard_path
    assert notification.reload.read?

    patch dismiss_system_notification_path(notification)
    assert_redirected_to dashboard_path
    assert notification.reload.dismissed?
  end
end
