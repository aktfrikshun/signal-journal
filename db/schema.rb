# This file is auto-generated from the current state of the database. Instead
# of editing this file, please use the migrations feature of Active Record to
# incrementally modify your database, and then regenerate this schema definition.
#
# This file is the source Rails uses to define your schema when running `bin/rails
# db:schema:load`. When creating a new database, `bin/rails db:schema:load` tends to
# be faster and is potentially less error prone than running all of your
# migrations from scratch. Old migrations may fail to apply correctly if those
# migrations use external dependencies or application code.
#
# It's strongly recommended that you check this file into your version control system.

ActiveRecord::Schema[8.1].define(version: 2026_04_10_090000) do
  # These are extensions that must be enabled in order to support this database
  enable_extension "pg_catalog.plpgsql"

  create_table "price_snapshots", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.decimal "day_high", precision: 12, scale: 4
    t.decimal "day_low", precision: 12, scale: 4
    t.boolean "fallback_used", default: false, null: false
    t.decimal "price", precision: 12, scale: 4, null: false
    t.string "provider"
    t.string "quote_quality"
    t.bigint "signal_recommendation_id", null: false
    t.datetime "snapshot_at", null: false
    t.string "symbol", null: false
    t.datetime "updated_at", null: false
    t.bigint "volume"
    t.index ["signal_recommendation_id"], name: "index_price_snapshots_on_signal_recommendation_id"
    t.index ["symbol", "snapshot_at"], name: "index_price_snapshots_on_symbol_and_snapshot_at"
  end

  create_table "signal_alerts", force: :cascade do |t|
    t.datetime "acknowledged_at"
    t.string "alert_type", null: false
    t.string "category", null: false
    t.datetime "created_at", null: false
    t.datetime "dismissed_at"
    t.text "message", null: false
    t.text "metadata"
    t.bigint "previous_signal_analysis_id"
    t.string "severity", null: false
    t.bigint "signal_analysis_id", null: false
    t.string "symbol"
    t.datetime "triggered_at", null: false
    t.datetime "updated_at", null: false
    t.index ["category", "triggered_at"], name: "index_signal_alerts_on_category_and_triggered_at"
    t.index ["previous_signal_analysis_id"], name: "index_signal_alerts_on_previous_signal_analysis_id"
    t.index ["signal_analysis_id"], name: "index_signal_alerts_on_signal_analysis_id"
    t.index ["symbol", "alert_type", "triggered_at"], name: "index_signal_alerts_on_symbol_and_alert_type_and_triggered_at"
    t.index ["triggered_at"], name: "index_signal_alerts_on_triggered_at"
  end

  create_table "signal_analyses", force: :cascade do |t|
    t.string "ai_model_name"
    t.date "analysis_date", null: false
    t.string "analysis_stage"
    t.text "bad_reasons"
    t.text "breakout_notes"
    t.decimal "breakout_score", precision: 8, scale: 2
    t.boolean "buy_now_eligible", default: false, null: false
    t.decimal "compounder_score", precision: 8, scale: 2
    t.string "confidence"
    t.datetime "created_at", null: false
    t.decimal "deterministic_score", precision: 8, scale: 2
    t.decimal "dividend_growth_rate", precision: 8, scale: 2
    t.decimal "dividend_quality_score", precision: 8, scale: 2
    t.decimal "dividend_yield", precision: 8, scale: 2
    t.string "entry_timing"
    t.text "good_reasons"
    t.text "metadata"
    t.text "momentum_notes"
    t.decimal "momentum_score", precision: 8, scale: 2
    t.decimal "paper_return_pct", precision: 8, scale: 2
    t.decimal "payout_ratio", precision: 8, scale: 2
    t.decimal "pre_breakout_score", precision: 8, scale: 2
    t.decimal "price_return_1y", precision: 8, scale: 2
    t.decimal "price_return_3y", precision: 8, scale: 2
    t.decimal "pullback_quality_score", precision: 8, scale: 2
    t.decimal "ranking_score", precision: 8, scale: 2
    t.text "raw_response"
    t.string "recommendation"
    t.decimal "reward_risk_ratio", precision: 8, scale: 2
    t.bigint "signal_recommendation_id", null: false
    t.string "source", null: false
    t.boolean "starter_candidate", default: false, null: false
    t.text "starter_candidate_reasons"
    t.string "strategy_type"
    t.text "summary"
    t.string "theme"
    t.decimal "theme_alignment_score", precision: 8, scale: 2
    t.decimal "total_return_1y", precision: 8, scale: 2
    t.decimal "total_return_3y", precision: 8, scale: 2
    t.decimal "trend_quality_score", precision: 8, scale: 2
    t.datetime "updated_at", null: false
    t.decimal "valuation_extension_score", precision: 8, scale: 2
    t.decimal "volatility_control_score", precision: 8, scale: 2
    t.text "what_to_watch"
    t.integer "years_of_dividend_growth"
    t.index ["analysis_date"], name: "index_signal_analyses_on_analysis_date"
    t.index ["analysis_stage"], name: "index_signal_analyses_on_analysis_stage"
    t.index ["entry_timing"], name: "index_signal_analyses_on_entry_timing"
    t.index ["signal_recommendation_id", "analysis_date", "source"], name: "index_signal_analyses_unique", unique: true
    t.index ["signal_recommendation_id"], name: "index_signal_analyses_on_signal_recommendation_id"
    t.index ["starter_candidate"], name: "index_signal_analyses_on_starter_candidate"
    t.index ["strategy_type"], name: "index_signal_analyses_on_strategy_type"
    t.index ["theme"], name: "index_signal_analyses_on_theme"
  end

  create_table "signal_intraday_states", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "last_alert_hash"
    t.datetime "last_checked_at", null: false
    t.string "last_entry_timing"
    t.decimal "last_price", precision: 12, scale: 4
    t.string "last_recommendation"
    t.decimal "last_score", precision: 8, scale: 2
    t.text "metadata"
    t.bigint "signal_analysis_id", null: false
    t.bigint "signal_recommendation_id", null: false
    t.string "symbol", null: false
    t.datetime "updated_at", null: false
    t.index ["last_alert_hash"], name: "index_signal_intraday_states_on_last_alert_hash"
    t.index ["last_checked_at"], name: "index_signal_intraday_states_on_last_checked_at"
    t.index ["signal_analysis_id", "last_checked_at"], name: "idx_on_signal_analysis_id_last_checked_at_9bcbfcdca3"
    t.index ["signal_analysis_id"], name: "index_signal_intraday_states_on_signal_analysis_id"
    t.index ["signal_recommendation_id"], name: "index_signal_intraday_states_on_signal_recommendation_id", unique: true
    t.index ["symbol"], name: "index_signal_intraday_states_on_symbol"
  end

  create_table "signal_recommendations", force: :cascade do |t|
    t.text "ai_notes"
    t.decimal "analyst_upside", precision: 12, scale: 4
    t.integer "asset_intensity_score"
    t.integer "breakout_trade_score"
    t.decimal "chartinglens_entry_price", precision: 12, scale: 4
    t.integer "compounder_score"
    t.datetime "created_at", null: false
    t.string "decision"
    t.text "decision_notes"
    t.datetime "dividend_data_refreshed_at"
    t.decimal "dividend_growth_rate", precision: 8, scale: 2
    t.integer "dividend_growth_years"
    t.decimal "dividend_yield", precision: 8, scale: 2
    t.integer "entry_score"
    t.datetime "first_seen_at"
    t.datetime "fundamentals_refreshed_at"
    t.integer "held_days"
    t.string "industry"
    t.decimal "last_price", precision: 12, scale: 4
    t.datetime "latest_price_at"
    t.decimal "payout_ratio", precision: 8, scale: 2
    t.integer "personal_rating"
    t.decimal "price_return_1y", precision: 8, scale: 2
    t.decimal "price_return_3y", precision: 8, scale: 2
    t.date "recommendation_date", null: false
    t.decimal "resistance_price", precision: 12, scale: 4
    t.string "sector"
    t.text "signal_snapshot"
    t.string "signal_type"
    t.string "source", null: false
    t.string "status", default: "new", null: false
    t.decimal "stop_loss_price", precision: 12, scale: 4
    t.string "strategy_type"
    t.string "sub_theme"
    t.decimal "support_price", precision: 12, scale: 4
    t.string "symbol", null: false
    t.decimal "target_price", precision: 12, scale: 4
    t.string "theme"
    t.integer "theme_alignment_score"
    t.text "thesis"
    t.decimal "total_return_1y", precision: 8, scale: 2
    t.decimal "total_return_3y", precision: 8, scale: 2
    t.datetime "updated_at", null: false
    t.decimal "win_rate", precision: 12, scale: 4
    t.index ["industry"], name: "index_signal_recommendations_on_industry"
    t.index ["sector"], name: "index_signal_recommendations_on_sector"
    t.index ["status"], name: "index_signal_recommendations_on_status"
    t.index ["strategy_type", "theme"], name: "index_signal_recommendations_on_strategy_type_and_theme"
    t.index ["strategy_type"], name: "index_signal_recommendations_on_strategy_type"
    t.index ["symbol", "recommendation_date", "source"], name: "idx_on_symbol_recommendation_date_source_7d0d418325", unique: true
    t.index ["symbol"], name: "index_signal_recommendations_on_symbol"
    t.index ["theme"], name: "index_signal_recommendations_on_theme"
  end

  create_table "system_heartbeats", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.integer "failure_count", default: 0, null: false
    t.string "key", null: false
    t.datetime "last_failure_at"
    t.datetime "last_run_at"
    t.datetime "last_success_at"
    t.text "metadata"
    t.string "status", default: "idle", null: false
    t.text "summary"
    t.datetime "updated_at", null: false
    t.index ["key"], name: "index_system_heartbeats_on_key", unique: true
  end

  create_table "system_notifications", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.datetime "dismissed_at"
    t.datetime "emailed_at"
    t.string "kind", null: false
    t.text "message", null: false
    t.text "metadata"
    t.datetime "read_at"
    t.string "severity", default: "low", null: false
    t.bigint "source_id"
    t.string "source_type"
    t.string "symbol"
    t.string "title", null: false
    t.datetime "triggered_at", null: false
    t.datetime "updated_at", null: false
    t.index ["kind", "symbol", "triggered_at"], name: "index_system_notifications_on_kind_and_symbol_and_triggered_at"
    t.index ["source_type", "source_id"], name: "index_system_notifications_on_source"
    t.index ["triggered_at"], name: "index_system_notifications_on_triggered_at"
  end

  create_table "trade_fills", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "fill_type"
    t.datetime "filled_at"
    t.decimal "price", precision: 12, scale: 4
    t.decimal "quantity", precision: 12, scale: 4
    t.bigint "trade_id", null: false
    t.datetime "updated_at", null: false
    t.index ["trade_id"], name: "index_trade_fills_on_trade_id"
  end

  create_table "trades", force: :cascade do |t|
    t.string "broker"
    t.datetime "closed_at"
    t.datetime "created_at", null: false
    t.decimal "entry_price", precision: 12, scale: 4
    t.decimal "exit_price", precision: 12, scale: 4
    t.decimal "exit_quantity", precision: 12, scale: 4
    t.string "exit_reason"
    t.decimal "initial_quantity", precision: 12, scale: 4
    t.text "notes"
    t.datetime "opened_at"
    t.decimal "result_amount", precision: 12, scale: 4
    t.decimal "result_percent", precision: 12, scale: 4
    t.bigint "signal_recommendation_id", null: false
    t.string "state", default: "open", null: false
    t.decimal "stop_price", precision: 12, scale: 4
    t.decimal "target_price", precision: 12, scale: 4
    t.datetime "updated_at", null: false
    t.index ["signal_recommendation_id"], name: "index_trades_on_signal_recommendation_id"
  end

  create_table "watchlist_memberships", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.bigint "signal_recommendation_id", null: false
    t.datetime "updated_at", null: false
    t.bigint "watchlist_id", null: false
    t.index ["signal_recommendation_id"], name: "index_watchlist_memberships_on_signal_recommendation_id"
    t.index ["watchlist_id", "signal_recommendation_id"], name: "index_watchlist_memberships_unique", unique: true
    t.index ["watchlist_id"], name: "index_watchlist_memberships_on_watchlist_id"
  end

  create_table "watchlist_symbol_exclusions", force: :cascade do |t|
    t.datetime "created_at", null: false
    t.string "symbol", null: false
    t.datetime "updated_at", null: false
    t.bigint "watchlist_id", null: false
    t.index ["symbol"], name: "index_watchlist_symbol_exclusions_on_symbol"
    t.index ["watchlist_id", "symbol"], name: "index_watchlist_symbol_exclusions_unique", unique: true
    t.index ["watchlist_id"], name: "index_watchlist_symbol_exclusions_on_watchlist_id"
  end

  create_table "watchlists", force: :cascade do |t|
    t.boolean "active", default: true, null: false
    t.datetime "created_at", null: false
    t.text "description"
    t.datetime "last_analysis_run_at"
    t.datetime "last_price_refresh_at"
    t.string "name", null: false
    t.string "strategy_mode"
    t.boolean "system_managed", default: false, null: false
    t.string "theme"
    t.datetime "updated_at", null: false
    t.index ["active"], name: "index_watchlists_on_active"
    t.index ["name"], name: "index_watchlists_on_name"
    t.index ["strategy_mode"], name: "index_watchlists_on_strategy_mode"
    t.index ["theme"], name: "index_watchlists_on_theme"
  end

  add_foreign_key "price_snapshots", "signal_recommendations"
  add_foreign_key "signal_alerts", "signal_analyses"
  add_foreign_key "signal_alerts", "signal_analyses", column: "previous_signal_analysis_id"
  add_foreign_key "signal_analyses", "signal_recommendations"
  add_foreign_key "signal_intraday_states", "signal_analyses"
  add_foreign_key "signal_intraday_states", "signal_recommendations"
  add_foreign_key "trade_fills", "trades"
  add_foreign_key "trades", "signal_recommendations"
  add_foreign_key "watchlist_memberships", "signal_recommendations"
  add_foreign_key "watchlist_memberships", "watchlists"
  add_foreign_key "watchlist_symbol_exclusions", "watchlists"
end
