# Signal Journal

A personal Rails app for importing ChartingLens signals, tracking multi-strategy investing ideas, refreshing prices, and reviewing setups with conservative decision support.

## Core Workflows

- Import one or many ChartingLens signals into `SignalRecommendation`
- Organize active work through first-class watchlists
- Track manual and theme-watchlist names alongside imported breakouts
- Review, edit, and manage recommendations and linked trades
- Refresh tracked prices and store `PriceSnapshot` history for watchlisted symbols
- Run watchlist-scoped analysis to rank active setups into:
  - Best candidates for action
  - Worth watching
  - Pass for now

The analysis feature is decision support only. It does not place trades and it is not financial advice.

## Strategy Types And Themes

Signal Journal now supports four strategy styles in the same journal:

- `breakout_trade`
  - preserves the original ChartingLens workflow
  - focuses on entry score, reward/risk, momentum, breakout readiness, quote quality, and staleness
- `trend_compounder`
  - favors steady uptrends, resilient pullbacks, higher highs / higher lows, and moderate volatility
- `dividend_compounder`
  - rewards durable dividend yield plus trend quality and dividend-growth history
- `theme_watchlist`
  - supports manually tracked long-term idea lists without turning the app into a brokerage workflow

Themes are lightweight metadata attached to recommendations and analyses. Current themes include:

- `power_demand`
- `grid_infrastructure`
- `utility_scale_energy`
- `asset_ownership`
- `storage`
- `nuclear`
- `robotics_watchlist`
- `general`

The theme layer is intentionally interpretable. `theme_alignment_score` can boost ranking for names tied to power demand, grid buildout, utility-scale infrastructure, asset ownership, storage, or nuclear, but it is not meant to overpower weak underlying setups.

## Analyze Today's Signals

The analysis workflow has two layers:

- Deterministic analysis:
  - Always available
  - Scores each recommendation with simple, adjustable rules
  - Uses strategy-aware inputs instead of forcing every name into a breakout model
  - Stores breakout and compounder fields side by side:
    - `deterministic_score`
    - `momentum_score`
    - `breakout_score`
    - `compounder_score`
    - `theme_alignment_score`
  - Generates conservative summaries, reasons, and watch items even when data is incomplete
- Optional AI explanation:
  - Only runs when explicitly enabled
  - Receives structured signal data from the deterministic layer
  - Can refine the explanation and recommendation framing
  - Fails open back to deterministic-only analysis if the API is missing or the request fails

Analysis results are persisted in `SignalAnalysis` so the page does not recompute them on every load.

## Watchlist-Driven Workflow

Watchlists are now the primary unit of active workflow in Signal Journal.

- `Watchlist` stores:
  - `name`
  - `description`
  - `active`
  - `strategy_mode`
  - `theme`
- `WatchlistMembership` links many `SignalRecommendation` rows into each watchlist
- a signal can belong to multiple watchlists

This changes the default operating model:

- imported signals can exist in history without active attention
- only watchlisted symbols participate in the active refresh workflow
- only watchlisted symbols are included in default analysis runs
- each watchlist has its own:
  - symbol roster
  - price refresh
  - analysis run
  - analysis page

### Managing Watchlists

Use the `Watchlists` section in the main navigation to:

- create, edit, and delete watchlists
- mark watchlists active or inactive
- add existing signals to a watchlist
- remove memberships
- add a symbol directly to a watchlist

When you add a symbol directly and no matching `SignalRecommendation` exists yet, Signal Journal creates a lightweight manual record with:

- `source = "Manual"`
- a sensible default `strategy_type` derived from the watchlist strategy mode
- the watchlist theme when one is present

### Watchlist Analysis

Each watchlist has an analysis page with:

- summary counts for `buy`, `hold`, and `sell`
- a recommendation table with score, quote quality, reasons, risks, and current price
- links back to the full signal detail page

The watchlist page uses a simple presentation mapping:

- `buy_now`
- `accumulate`
- `strong_compounder`
  - shown as `Buy`
- `watch`
- `starter_candidate`
  - shown as `Hold`
- `skip`
- `avoid`
  - shown as `Sell`

This keeps the UI readable while preserving the underlying tactical versus compounder scoring logic in `SignalAnalysis`.

`Buy Now` is intentionally rare and remains breakout-specific. A breakout signal only becomes `Buy Now` when setup quality, quote quality, momentum, and breakout gates all pass. Compounder-style names reuse the normalized internal recommendation values, but the UI renders strategy-aware language such as `accumulate`, `strong compounder`, `watch`, or `avoid`.

Breakout analysis now also supports a narrow intermediate layer for strong near-breakout setups:

- `Buy Now`
  - fully confirmed breakout signal
  - highest-confidence actionable state
- `Starter Candidate`
  - still stored as an internal `watch`, but surfaced as a distinct UI label when the setup is strong, quote quality is clean, and pre-breakout tension is real
  - intended for partial or early attention, not a broad loosening of the system
- `Watch`
  - valid setup, but not strong enough for early action
- `Skip`
  - weak, incomplete, invalidated, or noisy setup

`pre_breakout_score` explains how close a breakout watch is to becoming actionable before full confirmation. It helps distinguish a boring watch from a rare early-actionable watch without weakening the stricter `Buy Now` gates.

Pricing refresh is now separated from analysis. Analyze Today uses the latest stored prices for watchlisted symbols and warns when too many active names still have stale or missing quotes.

The app uses a manual Sidekiq fan-out for stale pricing refreshes. From the dashboard jobs section, you can enqueue a refresh pass that finds symbols not updated yet today and fans them out into delayed batches. By default it enqueues batches of `8` symbols spaced `1` minute apart, prioritizing `new` signals first. You can also fetch pricing on demand from each signal row or show page via `Fetch Latest Pricing`.

Compounders now have a parallel intake path as well. Signal Journal keeps a curated universe in `config/compounder_universe.yml`, syncs those symbols into `SignalRecommendation`, enriches them through Twelve Data, and then runs the same persisted analysis flow the dashboard already uses for tactical signals.

If prices change after an analysis has already been saved, the Analyze Today page marks that saved analysis as out of date and prompts you to re-run analysis with current prices.

## Setup

### Prerequisites

- Docker and Docker Compose, or
- Ruby 3.4.1 with PostgreSQL

### Quick Start

```bash
git clone <repository-url>
cd signal-journal
docker compose up
docker compose run --rm web bin/rails db:setup
docker compose run --rm web bin/rails db:seed
```

### Development Commands

```bash
docker compose run --rm web bin/rails db:migrate
docker compose run --rm test
docker compose run --rm web bin/rails console
docker compose run --rm web bin/rails runner 'RefreshTrackedPricesJob.perform_now'
docker compose run --rm web bin/rails runner 'BackfillDailyCloseJob.perform_now'
docker compose run --rm web bin/rails runner 'RefreshStalePricesJob.perform_now'
docker compose run --rm web bin/rails runner 'RefreshCompounderUniverseJob.perform_now'
docker compose run --rm web bin/rake signals:backup
```

If you are running locally without Docker, use `bin/rails ...` instead.

## Environment Variables

### Market Data

```bash
MARKET_DATA_PROVIDER=twelvedata
TWELVEDATA_API_KEY=your_api_key_here
FINNHUB_API_KEY=your_api_key_here
ALPHA_VANTAGE_API_KEY=your_api_key_here
```

Supported providers:

- `twelvedata`
- `finnhub`
- `alpha_vantage`

`twelvedata` is the preferred default because it is simple to wire up and returns the fields we need for analysis.

When no provider is configured, or when the configured provider fails, the app falls back to deterministic stub data as a last resort.

Quote refresh returns structured metadata for each symbol, including the provider, whether fallback data was used, and a `quote_quality` value. The stub provider is deterministic by symbol to avoid one shared placeholder quote across many names.

When using Twelve Data, the app batches symbols into small quote requests instead of fetching one name at a time. The default request batch size is `8` symbols per request.

For higher-quality deterministic analysis, the app may also request a small recent daily time series from Twelve Data for stronger candidates. That history is used to estimate short-term momentum and breakout readiness conservatively.

For curated compounder names, Twelve Data also powers a background enrichment layer:

- `profile`-style metadata is used for sector and industry tagging when available
- dividend history is used to estimate dividend growth rate and trailing growth years
- longer daily price history is used to derive 1Y and 3Y price returns
- total return is currently approximated as price return plus current dividend yield when a fuller dividend total-return series is not available

The compounder universe pipeline is additive. It does not replace the breakout workflow and it does not fetch data directly from the dashboard request cycle.

If Twelve Data responds with HTTP `429`, the app logs the rate-limit event, sleeps for `60` seconds, and retries that batch once. If the retry still fails, the affected symbols are marked as fallback/error and the refresh continues safely.

The app also runs quote-quality checks after refresh to detect suspicious patterns such as:

- repeated identical prices across many symbols
- fallback-heavy refreshes
- prices that look wildly inconsistent with the signal structure

If quote warnings appear on the analysis page, treat the results cautiously. Quote-quality issues mean the analysis may not be trustworthy even if the signal itself looks strong.

The Analyze Today page also shows how many quotes came from a real provider versus fallback data so you can see whether a run was grounded in live market data.

## Pricing Refresh

The stale-price coordinator job is:

```bash
bin/rails runner 'RefreshStalePricesJob.perform_now'
```

It is designed to:

- only refresh symbols that are in active watchlists and have not been updated yet today
- prioritize `new` signals before older tracked setups
- split stale symbols into delayed jobs instead of refreshing everything inline
- default to batches of 8 symbols spaced 1 minute apart
- preserve existing `last_price` values when a fresh quote fails

You can also refresh prices from an individual watchlist page, which limits the refresh to just that watchlist’s members.

In this Docker setup, Sidekiq runs in the `worker` service and executes each delayed stale-price batch after you enqueue the coordinator job from the dashboard or a Rails command.

The batch fan-out can be tuned with:

```bash
REFRESH_STALE_PRICES_BATCH_SIZE=8
REFRESH_STALE_PRICES_BATCH_SPACING_MINUTES=1
```

## Job Visibility

The app mounts the Sidekiq Web UI at `/admin/sidekiq`.

- In development and test it is available directly.
- In production you can protect it with:

```bash
SIDEKIQ_WEB_USERNAME=admin
SIDEKIQ_WEB_PASSWORD=change_me
```

The main dashboard also shows a lightweight summary of queued, scheduled, retrying, and processed jobs.

## Intraday Monitoring And Notifications

Signal Journal now runs a daytime market pulse through `Signals::IntradayMonitorJob`.

- scheduler cadence:
  - every `5` minutes during market hours for price refresh and lightweight monitoring
  - every `10` minutes for heavier analysis refresh, alert generation, and notification dispatch
- market-hours window:
  - weekdays
  - `09:30` to `16:00` in `America/New_York`
- config:
  - `config/intraday_monitor.yml`
  - `SIGNALS_INTRADAY_ENABLED=false` disables the recurring scheduler without removing the manual dashboard controls

The daytime cycle is:

1. refresh monitored prices
2. refresh compounder enrichment when an analysis cycle is due
3. rerun analysis for the monitored set
4. generate state-transition alerts
5. store in-app notifications
6. send email for medium/high priority notification types

The monitored set is intentionally narrower than the full universe. It prioritizes watchlisted names, especially:

- elite and strong names
- starter candidates
- active watch names
- compounder candidates
- symbols with recent alerts

### Verifying The Scheduler

You can confirm the system is alive in three places:

- the dashboard header and pricing strip:
  - `Live Monitoring Active`
  - `Last scheduler pulse`
  - `Last notification dispatch`
- the `Recent Notifications` section:
  - shows both market events and scheduler failures
- Sidekiq Web at `/admin/sidekiq`

The app also persists heartbeat rows for:

- `scheduler_pulse`
- `market_pulse`
- `price_refresh`
- `analysis_refresh`
- `alert_generation`
- `notification_dispatch`

If a cycle fails, the failure is logged, stored in `SystemHeartbeat`, and surfaced as an in-app notification. Repeated scheduler failures can also send email.

### Notification Channels

Phase 1 notification channels are:

- in-app notifications on the dashboard
- email notifications through Action Mailer

Email delivery is provider-agnostic at the app layer. Configure Action Mailer with the SMTP or transactional provider you prefer, such as Zoho or Postmark, and then enable the Signal Journal notification layer with:

```bash
NOTIFICATION_EMAIL_ENABLED=true
NOTIFICATION_EMAIL_RECIPIENTS=you@example.com
NOTIFICATION_EMAIL_PROVIDER=postmark
NOTIFICATION_EMAIL_COOLDOWN_MINUTES=60
MAILER_SENDER=signals@example.com
```

The business logic does not hard-code Postmark or Zoho. It uses Action Mailer, and the provider-specific configuration stays in environment or Rails mailer settings.

## Signal Backup

You can export a JSON backup of all signal recommendations from the dashboard with `Export Signals Backup`.

You can also write a local backup file from the command line:

```bash
docker compose run --rm web bin/rake signals:backup
```

That task writes a JSON file to `tmp/backups/` so imports are recoverable outside the database.

### Optional AI Analysis

```bash
ANALYSIS_AI_ENABLED=true
OPENAI_API_KEY=your_api_key_here
OPENAI_MODEL=gpt-4.1-mini
```

If `ANALYSIS_AI_ENABLED` is not `true`, or if `OPENAI_API_KEY` is missing, the feature stays in deterministic-only mode.

## Manual Analysis Run

From the UI:

1. Import today’s ChartingLens signals.
2. Start the manual price-refresh fan-out from the dashboard jobs section, or use `Fetch Latest Pricing` on a specific signal if needed.
3. Open `Analyze Today`.
4. Click `Analyze Today's Signals`.

From a Rails runner:

```bash
bin/rails runner 'signals = SignalRecommendation.for_recommendation_date(Date.current).includes(:trade); results = Signals::RecommendationAnalyzer.analyze(recommendations: signals); puts results.map { |row| [row[:symbol], row[:recommendation], row[:deterministic_score]] }.inspect'
```

The UI workflow is the intended path. The runner example is only useful for debugging deterministic analysis output.

## Prepare Chloe Brief

After you refresh prices and run Analyze Today, you can open a Chloe brief to generate a compact copyable brief from saved analysis.

- Rails remains the source of truth for prices, scoring, tracking, and candidate selection.
- Chloe is the explanation and recommendation layer after you paste the brief into chat.
- Available brief modes include:
  - today’s breakout brief
  - theme brief, for example `power_demand`
  - compounder brief
  - dividend + power demand crossover brief
- The brief includes strategy type, theme, sub-theme, theme alignment, starter-candidate status, pre-breakout score, and dividend/compounder fields when relevant.
- Quote fallback/suspect rows and incomplete-data rows are excluded by default to keep the brief concise.

## Manual And Theme Watchlists

Manual idea entry is a first-class workflow now. You can create `SignalRecommendation` rows with sources such as:

- `ChartingLens`
- `Chloe`
- `Manual`
- `ThemeWatch`

## Compounder Universe Pipeline

Signal Journal can now build a maintained compounder sleeve alongside daily breakout imports.

- Curated universe definition:
  - stored in `config/compounder_universe.yml`
  - each entry includes symbol, source, default strategy type, theme, sub-theme, active flag, sector/industry fallback, and rationale notes
- Sync layer:
  - `Signals::CompounderUniverseSync` upserts the curated candidates into `SignalRecommendation` for the current analysis date
- Twelve Data enrichment:
  - `MarketData::Providers::TwelveDataFundamentalsProvider`
  - `MarketData::Providers::TwelveDataDividendsProvider`
  - `MarketData::CompounderEnrichmentService`
- Orchestration:
  - `RefreshCompounderUniverseJob`
  - syncs the universe
  - refreshes current pricing
  - enriches sector, industry, dividend, and return fields
  - reruns deterministic analysis and persists `SignalAnalysis`

Current compounder metrics are a mix of exact and approximate values:

- Exact or source-backed when available:
  - quote-based current price
  - sector / industry
  - dividend history rows
  - payout ratio and dividend yield when Twelve Data returns them
- Derived or approximate in the current MVP:
  - dividend growth rate from annualized dividend history
  - years of dividend growth from trailing annual dividend totals
  - 1Y / 3Y price return from daily close history
  - 1Y / 3Y total return as price return plus current dividend yield when a fuller total-return series is not available

To add new sectors or names later, update `config/compounder_universe.yml` and rerun:

```bash
bin/rails runner 'RefreshCompounderUniverseJob.perform_now'
```

This keeps Rails as the system of record for both short-term breakout candidates and long-term macro/theme ideas. The app does not place trades, does not auto-trade, and does not try to become a brokerage product.

## Missed Winners Review

Signal Journal now includes a deterministic missed-winners review page at `/review/missed_winners`.

The point of this feature is not to blame every non-trade in hindsight. Instead, Rails reviews non-acted recommendations that later became meaningful winners and classifies them into one of three buckets:

- `high_quality_miss`
  - a strong candidate at the time that later worked well
  - useful for checking whether the system or the user was too strict
- `early_move`
  - the stock later ran, but the move happened before the app's confirmation thresholds were met
  - useful for understanding timing gaps without weakening discipline automatically
- `noise`
  - the stock rallied later, but the original setup still looked weak, incomplete, or unreliable
  - useful as a reminder that not every missed winner should have been bought

The classifier is deterministic and fully inside Rails. It uses explainable fields such as:

- `deterministic_score`
- `momentum_score`
- `breakout_score`
- `reward_risk_ratio`
- `quote_quality`
- `decision`
- trade presence
- `current_return_pct`
- `max_gain_seen_pct`
- `max_drawdown_seen_pct`

By default the report reviews the last `14` days, but it can also be filtered by strategy type, theme, and source.

If a missed winner was already flagged as a `Starter Candidate` or had a strong `pre_breakout_score`, the review can use that as additional evidence for `high_quality_miss` or `early_move` without automatically treating every winner as a system mistake.

`max_gain_seen_pct` is audited against the original `chartinglens_entry_price`, not the first tracked snapshot. The intended formula is:

`((max_tracked_price - chartinglens_entry_price) / chartinglens_entry_price) * 100`

That keeps the review from overstating gains when early snapshots, low-priced stubs, or bad denominators would otherwise distort the result.

## System Tuning Suggestions

Signal Journal also includes a deterministic system-tuning page at `/review/system_tuning`.

This feature looks at recent:

- missed winners
- acted trades
- watch / buy_now / skip behavior
- starter-candidate behavior
- quote quality
- staleness
- reward / risk

Then Rails generates a short list of explainable suggestions such as:

- consider reviewing a starter-candidate threshold
- consider penalizing low win-rate watch names more strongly
- continue suppressing noisy low-quality setups
- continue treating incomplete-data rows cautiously

Important guardrails:

- suggestions are deterministic and rule-based
- the app does not auto-change thresholds
- the page is for pattern review, not hidden optimization
- “keep current behavior” suggestions are intentional, so the system does not sound like it always wants to fiddle with the engine

Use System Tuning Suggestions alongside Missed Winners Review: the missed-winners page shows what kind of names got away, while the tuning page suggests whether the rules appear too strict, appropriately selective, or in need of a small targeted adjustment.

## Testing

```bash
docker compose run --rm test
```

Test isolation notes:

- Development, test, and production use separate database names via `DATABASE_*` and `TEST_DATABASE_*` environment variables.
- If your `.env` defines `DATABASE_URL`, the dedicated `test` service overrides it to a test-only database URL so test runs cannot inherit the development database by accident.
- The dedicated `test` Docker Compose service runs with `RAILS_ENV=test`.
- `test/test_helper.rb` aborts immediately if a test run points at a database name containing `development` or `production`.
- Test parallelism is capped to `1` worker by default until worker database naming is proven safe in this Docker setup.

Coverage includes:

- Model behavior for `SignalRecommendation`, `Trade`, and `SignalAnalysis`
- Deterministic multi-strategy scoring
- AI fallback behavior when analysis is unconfigured
- Price refresh and backfill jobs
- ChartingLens parsing
- Basic signal analysis controller flow

## Architecture

- Models:
  - `SignalRecommendation`
  - `SignalAnalysis`
  - `Trade`
  - `TradeFill`
  - `PriceSnapshot`
- Services:
  - `Signals::ChartingLensParser`
  - `Signals::RecommendationAnalyzer`
  - `Ai::SignalReviewService`
  - `MarketData::QuoteFetcher`
- Jobs:
  - `RefreshTrackedPricesJob`
  - `BackfillDailyCloseJob`

## Database Tables

- `signal_recommendations`: imported signals, status, decisions, and latest price fields
- `signal_analyses`: persisted daily analysis output, strategy-aware scoring, theme alignment, and optional AI enrichment
- `trades`: user-managed trade records
- `trade_fills`: partial fills for trades
- `price_snapshots`: tracked price history
