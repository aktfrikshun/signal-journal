module JobStatusHelper
  def job_status_badge_class(status)
    case status.to_s
    when "ok"
      "dashboard-pill dashboard-pill--success"
    when "running"
      "dashboard-pill dashboard-pill--info"
    when "failed"
      "dashboard-pill dashboard-pill--danger"
    when "closed_market", "disabled"
      "dashboard-pill dashboard-pill--muted"
    else
      "dashboard-pill dashboard-pill--slate"
    end
  end

  def job_status_count_label(value, empty: "—")
    return empty if value.blank? && value != 0

    value
  end
end
