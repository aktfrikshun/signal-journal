class NormalizeSignalRecommendationStatusAndTradeState < ActiveRecord::Migration[8.1]
  def up
    SignalRecommendation.reset_column_information
    execute "UPDATE signal_recommendations SET status = 'watching' WHERE status = 'watch'"
    execute "UPDATE signal_recommendations SET status = 'acted_on' WHERE status = 'buy'"
    execute "UPDATE signal_recommendations SET status = 'skipped' WHERE status = 'skip'"
    execute "UPDATE signal_recommendations SET status = 'new' WHERE status = 'new'"
    execute "UPDATE signal_recommendations SET status = 'closed' WHERE status = 'closed'"

    Trade.reset_column_information
    execute "UPDATE trades SET state = 'partially_closed' WHERE state = 'cancelled'"
    execute "UPDATE trades SET state = 'open' WHERE state = 'open'"
    execute "UPDATE trades SET state = 'closed' WHERE state = 'closed'"
  end

  def down
    execute "UPDATE signal_recommendations SET status = 'watch' WHERE status = 'watching'"
    execute "UPDATE signal_recommendations SET status = 'buy' WHERE status = 'acted_on'"
    execute "UPDATE signal_recommendations SET status = 'skip' WHERE status = 'skipped'"
    execute "UPDATE signal_recommendations SET status = 'new' WHERE status = 'new'"
    execute "UPDATE signal_recommendations SET status = 'closed' WHERE status = 'closed'"

    execute "UPDATE trades SET state = 'cancelled' WHERE state = 'partially_closed'"
    execute "UPDATE trades SET state = 'open' WHERE state = 'open'"
    execute "UPDATE trades SET state = 'closed' WHERE state = 'closed'"
  end
end
