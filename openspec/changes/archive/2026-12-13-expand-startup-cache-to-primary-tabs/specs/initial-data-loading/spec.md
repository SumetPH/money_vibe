# Spec Delta: initial-data-loading

## MODIFIED Requirements

### Requirement: Two-stage prioritized initial load
When priority modules are configured, the sync coordinator SHALL mark all registered modules as `loading` upfront, load the priority modules covering the four primary tabs (`accounts`, `transactions`, `categories`, `budgets`) in Stage 1, and start loading secondary modules (`recurring`, `cashFlow`) only after the priority stage settles. When no priority modules are configured, all modules SHALL load together in a single stage.

#### Scenario: Priority modules load before secondary modules
- **WHEN** `initialize()` runs with `priorityModules` set to the primary-tab modules (`accounts`, `transactions`, `categories`, `budgets`) and no cache hit
- **THEN** all registered modules enter `loading` state immediately, `accounts`, `transactions`, `categories`, and `budgets` start loading concurrently in Stage 1, and `recurring` and `cashFlow` do not start until Stage 1 finishes

#### Scenario: Default unprioritized initialization remains single-stage
- **WHEN** `initialize()` runs without any configured `priorityModules`
- **THEN** all registered module loaders start concurrently in a single stage

### Requirement: Cache-aware priority module initialization
When a local startup cache provides valid cached data and timestamps for primary-tab priority modules (`accounts`, `transactions`, `categories`, `budgets`), the sync coordinator SHALL mark those cached modules `ready` immediately before remote revalidation and SHALL skip redundant full downloads for modules whose remote `sync_logs` timestamp is not newer than the cached timestamp.

#### Scenario: Cached priority modules bypass blocking loading screen
- **WHEN** `initialize()` starts with valid cached snapshots for `accounts`, `transactions`, `categories`, and `budgets`
- **THEN** all four primary-tab modules transition to `ready` immediately before network fetches complete, switching to Budgets, Transactions, or Statistics or opening the add-transaction action requires no loading screen, and only modules with newer remote `sync_logs` timestamps are re-fetched

#### Scenario: Partial cache hit loads only missing primary-tab modules in Stage 1
- **WHEN** `initialize()` starts with valid cache for `accounts` and `transactions` but a cache miss or corrupted cache for `budgets` or `categories`
- **THEN** `accounts` and `transactions` become `ready` immediately while only the missing primary-tab module loads in Stage 1 before secondary modules (`recurring`, `cashFlow`) begin
