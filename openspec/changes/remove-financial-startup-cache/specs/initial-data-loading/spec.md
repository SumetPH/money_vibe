## MODIFIED Requirements

### Requirement: Two-stage prioritized initial load
When priority modules are configured, the sync coordinator SHALL mark all registered modules as `loading` upfront, load the priority modules covering the four primary tabs (`accounts`, `transactions`, `categories`, `budgets`) in Stage 1, and start loading secondary modules (`recurring`, `cashFlow`) only after the priority stage settles. When no priority modules are configured, all modules SHALL load together in a single stage.

#### Scenario: Priority modules load before secondary modules
- **WHEN** `initialize()` runs with `priorityModules` set to the primary-tab modules (`accounts`, `transactions`, `categories`, `budgets`)
- **THEN** all registered modules enter `loading` state immediately, `accounts`, `transactions`, `categories`, and `budgets` start loading concurrently in Stage 1, and `recurring` and `cashFlow` do not start until Stage 1 finishes

#### Scenario: Default unprioritized initialization remains single-stage
- **WHEN** `initialize()` runs without any configured `priorityModules`
- **THEN** all registered module loaders start concurrently in a single stage

## REMOVED Requirements

### Requirement: Cache-aware priority module initialization
**Reason**: Old balances must not become ready before remote loading.
**Migration**: Use the primary Neon loaders on each startup.

## ADDED Requirements

### Requirement: Fresh financial data across devices
The app SHALL load primary financial data from Neon each session, keep it in memory only and check remote changes when returning to the foreground.
#### Scenario: Old or damaged local snapshots
- **WHEN** a session starts with old or malformed financial snapshots
- **THEN** they are ignored and cleanup is attempted independently of loading
#### Scenario: Offline cold start
- **WHEN** a financial loader cannot reach Neon on startup
- **THEN** its module remains unavailable with a retry path instead of displaying old snapshots
#### Scenario: Rapid device switch
- **WHEN** the app resumes inside the normal navigation cooldown
- **THEN** check remote timestamps immediately and refresh changed modules
#### Scenario: Failed checkpoint
- **WHEN** data loaded but a sync log read failed
- **THEN** a later foreground check can reconcile the session without restarting
