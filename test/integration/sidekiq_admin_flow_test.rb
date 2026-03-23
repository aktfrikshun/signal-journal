require "test_helper"

class SidekiqAdminFlowTest < ActionDispatch::IntegrationTest
  test "sidekiq admin dashboard is mounted" do
    get sidekiq_web_path

    assert_response :success
    assert_match "Sidekiq", response.body
  end
end
