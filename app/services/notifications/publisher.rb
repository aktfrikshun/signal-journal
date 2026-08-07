module Notifications
  class Publisher
    ALERT_TITLES = {
      "breakout_confirmed" => "Breakout Confirmed",
      "starter_candidate_detected" => "Starter Candidate",
      "breakout_failed" => "Breakout Failed",
      "new_trend_leader" => "New Trend Leader",
      "dividend_leader_detected" => "Dividend Leader",
      "pullback_to_optimal_entry" => "Optimal Compounder Entry",
      "compounder_degrading" => "Compounder Degrading",
      "entered_elite_tier" => "Entered Elite Tier",
      "dropped_from_elite" => "Dropped From Elite",
      "large_score_increase" => "Large Score Increase",
      "large_score_decrease" => "Large Score Decrease",
      "became_late_entry" => "Late Entry Warning",
      "reward_risk_deterioration" => "Reward/Risk Deterioration",
      "confidence_drop" => "Confidence Drop",
      "data_quality_issue" => "Data Quality Issue",
      "support_violation" => "Support Violation",
      "rapid_momentum_shift" => "Rapid Momentum Shift",
      "sub_theme_strengthening" => "Sub-theme Strengthening",
      "new_theme_cluster" => "New Theme Cluster",
      "theme_rotation" => "Theme Rotation"
    }.freeze

    def self.publish_alerts!(alerts:)
      Array(alerts).filter_map do |alert|
        next if SystemNotification.active.exists?(source: alert)

        SystemNotification.create!(
          kind: alert.alert_type,
          title: ALERT_TITLES.fetch(alert.alert_type, alert.alert_type.to_s.humanize),
          message: alert.message,
          severity: alert.severity,
          symbol: alert.symbol,
          triggered_at: alert.triggered_at,
          metadata: {
            category: alert.category,
            signal_analysis_id: alert.signal_analysis_id,
            previous_signal_analysis_id: alert.previous_signal_analysis_id
          }.merge(alert.metadata_json).to_json,
          source: alert
        )
      end
    end

    def self.publish_system_event!(kind:, title:, message:, severity:, triggered_at: Time.current, symbol: nil, metadata: {}, source: nil)
      SystemNotification.create!(
        kind: kind,
        title: title,
        message: message,
        severity: severity,
        symbol: symbol,
        triggered_at: triggered_at,
        metadata: metadata.to_json,
        source: source
      )
    end
  end
end
