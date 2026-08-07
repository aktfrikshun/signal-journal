class JobStatusController < ApplicationController
  def index
    @job_status = Operations::JobStatusQuery.call
  end

  def enqueue_recent_imports_refresh
    count = Signals::RecentImportsScope.recommendations.size

    if count.zero?
      redirect_to job_status_path, notice: "No recent imported watchlist symbols need a forced refresh right now."
      return
    end

    result = Signals::RefreshRecentImportsJob.perform_later
    redirect_to job_status_path, notice: "Queued recent imports refresh for #{count} symbols (job #{result.job_id})."
  end
end
