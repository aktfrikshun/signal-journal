require "test_helper"

class SystemHeartbeatTest < ActiveSupport::TestCase
  setup do
    SystemHeartbeat.delete_all
  end

  test "record_success resets failures and updates timestamps" do
    heartbeat = SystemHeartbeat.record_failure!( "market_pulse", at: Time.current, summary: "boom", metadata: {} )

    SystemHeartbeat.record_success!("market_pulse", at: Time.current, summary: "ok", metadata: { count: 2 })
    heartbeat.reload

    assert_equal "ok", heartbeat.status
    assert_equal 0, heartbeat.failure_count
    assert heartbeat.last_success_at.present?
    assert_equal 2, heartbeat.metadata_json["count"]
  end
end
