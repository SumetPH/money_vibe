# portfolio-fast-load-and-atomic-trades Specification

## Purpose

Ensures stock portfolio detail screens open immediately from hydrated state without blocking database reloads, skips redundant external company-profile fetches when logos are already stored, persists refreshed market prices in a single batch operation, and executes stock buy/sell operations atomically in one database round-trip.

## Requirements

### Requirement: Cache-first portfolio entry without upfront blocking database reload
Opening the portfolio detail screen SHALL render holdings from already-hydrated in-memory state immediately and start fetching external market quotes and FX rates without awaiting a full `accounts` and `portfolio_holdings` reload from Supabase first.

#### Scenario: Opening portfolio detail starts quote refresh immediately
- **WHEN** the user navigates to a portfolio detail screen whose holdings are already present in memory
- **THEN** the screen displays the holdings immediately and begins fetching market quotes without issuing an upfront `GET /accounts` + `GET /portfolio_holdings` + secondary tables reload

#### Scenario: Explicit pull-to-refresh still refreshes remote persisted data and market quotes
- **WHEN** the user explicitly triggers pull-to-refresh (or presses the manual refresh button on Web) inside the portfolio detail screen
- **THEN** the screen refreshes persisted portfolio state and market quotes and updates the UI with the latest values

#### Scenario: Empty portfolio skips external quote and batch persistence calls
- **WHEN** the user opens a portfolio with zero holdings
- **THEN** the screen renders the empty state cleanly without calling external quote APIs or market-data persistence RPCs

### Requirement: Stored-logo short-circuit for holding profile enrichment
When saving a holding edit or stock buy, the application SHALL NOT call the external Finnhub company-profile API if the holding already has a stored logo URL for the same ticker; external profile lookup SHALL run only when no stored logo is present (or when the ticker changed to one without a stored logo).

#### Scenario: Buying more shares of a holding with a stored logo skips Finnhub profile fetch
- **WHEN** the user records a buy for an existing holding whose `logoUrl` is already stored in Supabase Storage
- **THEN** no external Finnhub `/stock/profile2` request or logo-mirroring Edge Function call is made during save

#### Scenario: Editing a holding with unchanged ticker and stored logo skips Finnhub profile fetch
- **WHEN** the user edits shares, cost basis, sell plan, or group of a holding that already has a stored logo URL and keeps the same ticker
- **THEN** the save skips Finnhub profile lookup and persists directly to Supabase

#### Scenario: Adding a new ticker without a stored logo still enriches or backfills cleanly
- **WHEN** the user adds or buys a ticker with no stored logo URL and Finnhub is configured
- **THEN** the application attempts profile enrichment or background logo backfill without blocking persistence if the external lookup fails or hits rate limits

### Requirement: Single-RPC batch market-data persistence without blocking UI refresh completion
When portfolio market prices, peak profit percentages, or portfolio FX rates are updated during a refresh, the application SHALL persist all changed holdings (and optional portfolio exchange rate) in a single Supabase RPC call instead of per-holding `PATCH` requests, and SHALL update in-memory state and clear the UI refreshing indicator as soon as market data is applied in memory.

#### Scenario: Refreshing multiple holdings issues one batch RPC instead of N+1 PATCHes
- **WHEN** a portfolio refresh receives updated prices for 10 holdings and an updated USD/THB exchange rate
- **THEN** in-memory holdings and quote cache update immediately, the UI refreshing indicator stops without waiting on database completion, and Supabase persistence executes via a single batch RPC call

#### Scenario: Unchanged market data skips database write completely
- **WHEN** fetched prices and peak profit values match existing holding values and the exchange rate has not changed beyond tolerance
- **THEN** no batch market-data RPC is sent to Supabase

#### Scenario: Partial quote failure does not overwrite prices or issue partial persistence
- **WHEN** one or more tickers fail to return a valid quote during portfolio refresh
- **THEN** holding prices are left unchanged, no price-update RPC is issued, and the user is informed of the incomplete tickers

### Requirement: Single-round-trip atomic stock buy and sell execution
Recording a stock buy or stock sell SHALL execute all database mutations (inserting the `stock_purchases` or `stock_trades` record, updating the portfolio account's `cash_balance`, and inserting, updating, or deleting the `portfolio_holdings` row) within a single atomic Supabase Postgres RPC call scoped to `auth.uid()`.

#### Scenario: Stock buy commits purchase, cash deduction, and holding update atomically in one RPC
- **WHEN** the user submits a valid stock buy (either for a new ticker or an existing holding)
- **THEN** one Supabase RPC call inserts the purchase, deducts `cash_balance` on the portfolio account, and inserts or updates the holding inside a single Postgres transaction

#### Scenario: Stock sell commits trade, cash addition, and holding update or deletion atomically in one RPC
- **WHEN** the user submits a valid partial or full stock sell
- **THEN** one Supabase RPC call inserts the `stock_trades` record, adds `cash_balance` to the portfolio account, and updates the remaining shares (or deletes the holding on full sell) inside a single Postgres transaction

#### Scenario: Database error during buy or sell leaves zero partial state
- **WHEN** the atomic buy or sell RPC fails due to validation, ownership check, constraint violation, or network timeout
- **THEN** Postgres rolls back the entire transaction so no orphaned trade/purchase or mismatched cash balance is persisted, and the provider rolls back its optimistic in-memory state and surfaces the error

#### Scenario: Invalid buy or sell inputs are rejected before network mutation
- **WHEN** a buy has non-positive shares or negative cash paid, or a sell has non-positive shares sold, shares sold exceeding held shares, or negative proceeds/cost basis
- **THEN** the provider rejects the operation immediately without modifying in-memory state or calling Supabase
