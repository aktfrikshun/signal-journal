module Signals
  class GenerateAlertsJob < ApplicationJob
    queue_as :default

    def perform(signal_analysis_ids:)
      analyses = SignalAnalysis.where(id: Array(signal_analysis_ids)).includes(:signal_recommendation).to_a
      alerts = Signals::AlertGenerator.call(current_analyses: analyses)
      Signals::DispatchNotificationsJob.perform_later(alert_ids: alerts.map(&:id)) if alerts.any?
      alerts
    end
  end
end
