# Signal Journal

A personal Rails app for importing ChartingLens signals, tracking decisions and trades, refreshing prices, and reviewing setups with conservative decision support.

## Core Workflows

- Import one or many ChartingLens signals into `SignalRecommendation`
- Review, edit, and manage recommendations and linked trades
- Refresh tracked prices and store `PriceSnapshot` history
- Run `Analyze Today's Signals` to rank today’s imported setups into:
  - Best candidates for action
  - Worth watching
  - Pass for now

The analysis feature is decision support only. It does not place trades and it is not financial advice.

## Analyze Today's Signals

The analysis workflow has two layers:

- Deterministic analysis:
  - Always available
  - Scores each recommendation with simple, adjustable rules
  - Uses fields like entry score, win rate, analyst upside, current price, target, stop, reward/risk, and open-trade status
  - Separates setup quality from readiness by storing:
    - `deterministic_score`
    - `momentum_score`
    - `breakout_score`
  - Generates conservative summaries, reasons, and watch items even when data is incomplete
- Optional AI explanation:
  - Only runs when explicitly enabled
  - Receives structured signal data from the deterministic layer
  - Can refine the explanation and recommendation framing
  - Fails open back to deterministic-only analysis if the API is missing or the request fails

Analysis results are persisted in `SignalAnalysis` so the page does not recompute them on every load.

`Buy Now` is intentionally rare. A signal only becomes `Buy Now` when setup quality, quote quality, momentum, and breakout gates all pass. Most decent setups should remain `Watch` until price action confirms readiness.

Pricing refresh is now separated from analysis. Analyze Today uses the latest stored prices and warns when too many of today's signals still have stale or missing quotes.

The app uses a manual Sidekiq fan-out for stale pricing refreshes. From the dashboard jobs section, you can enqueue a refresh pass that finds symbols not updated yet today and fans them out into delayed batches. By default it enqueues batches of `8` symbols spaced `1` minute apart, prioritizing `new` signals first. You can also fetch pricing on demand from each signal row or show page via `Fetch Latest Pricing`.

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

- only refresh symbols that have not been updated yet today
- prioritize `new` signals before older tracked setups
- split stale symbols into delayed jobs instead of refreshing everything inline
- default to batches of 8 symbols spaced 1 minute apart
- preserve existing `last_price` values when a fresh quote fails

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

After you refresh prices and run Analyze Today, you can open `Prepare Chloe Brief` to generate a compact daily brief from today’s saved analysis.

- Rails remains the source of truth for prices, scoring, tracking, and candidate selection.
- Chloe is the explanation and recommendation layer after you paste the brief into chat.
- The brief focuses on the strongest candidates:
  - all `buy_now`
  - the top `watch` names
  - a very small number of notable skips when useful
- Quote fallback/suspect rows and incomplete-data rows are excluded by default to keep the brief concise.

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
- Deterministic signal scoring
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
- `signal_analyses`: persisted daily analysis output and optional AI enrichment
- `trades`: user-managed trade records
- `trade_fills`: partial fills for trades
- `price_snapshots`: tracked price history
