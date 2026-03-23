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

ActiveRecord::Schema[8.1].define(version: 2026_03_21_100000) do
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

  create_table "signal_analyses", force: :cascade do |t|
    t.string "ai_model_name"
    t.date "analysis_date", null: false
    t.text "bad_reasons"
    t.text "breakout_notes"
    t.decimal "breakout_score", precision: 8, scale: 2
    t.boolean "buy_now_eligible", default: false, null: false
    t.string "confidence"
    t.datetime "created_at", null: false
    t.decimal "deterministic_score", precision: 8, scale: 2
    t.text "good_reasons"
    t.text "metadata"
    t.text "momentum_notes"
    t.decimal "momentum_score", precision: 8, scale: 2
    t.decimal "paper_return_pct", precision: 8, scale: 2
    t.decimal "ranking_score", precision: 8, scale: 2
    t.text "raw_response"
    t.string "recommendation"
    t.decimal "reward_risk_ratio", precision: 8, scale: 2
    t.bigint "signal_recommendation_id", null: false
    t.string "source", null: false
    t.text "summary"
    t.datetime "updated_at", null: false
    t.text "what_to_watch"
    t.index ["analysis_date"], name: "index_signal_analyses_on_analysis_date"
    t.index ["signal_recommendation_id", "analysis_date", "source"], name: "index_signal_analyses_unique", unique: true
    t.index ["signal_recommendation_id"], name: "index_signal_analyses_on_signal_recommendation_id"
  end

  create_table "signal_recommendations", force: :cascade do |t|
    t.text "ai_notes"
    t.decimal "analyst_upside", precision: 12, scale: 4
    t.decimal "chartinglens_entry_price", precision: 12, scale: 4
    t.datetime "created_at", null: false
    t.string "decision"
    t.text "decision_notes"
    t.integer "entry_score"
    t.datetime "first_seen_at"
    t.integer "held_days"
    t.decimal "last_price", precision: 12, scale: 4
    t.datetime "latest_price_at"
    t.integer "personal_rating"
    t.date "recommendation_date", null: false
    t.decimal "resistance_price", precision: 12, scale: 4
    t.text "signal_snapshot"
    t.string "signal_type"
    t.string "source", null: false
    t.string "status", default: "new", null: false
    t.decimal "stop_loss_price", precision: 12, scale: 4
    t.decimal "support_price", precision: 12, scale: 4
    t.string "symbol", null: false
    t.decimal "target_price", precision: 12, scale: 4
    t.text "thesis"
    t.datetime "updated_at", null: false
    t.decimal "win_rate", precision: 12, scale: 4
    t.index ["status"], name: "index_signal_recommendations_on_status"
    t.index ["symbol", "recommendation_date", "source"], name: "idx_on_symbol_recommendation_date_source_7d0d418325", unique: true
    t.index ["symbol"], name: "index_signal_recommendations_on_symbol"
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

  add_foreign_key "price_snapshots", "signal_recommendations"
  add_foreign_key "signal_analyses", "signal_recommendations"
  add_foreign_key "trade_fills", "trades"
  add_foreign_key "trades", "signal_recommendations"
end
