# optimistic-transaction-writes Specification

## Purpose

Provides responsive, non-blocking transaction saving by applying validated transaction creates and updates optimistically in memory and closing the form immediately while persisting to Supabase in the background, with full rollback and visible error reporting on failure.

## Requirements

### Requirement: Non-blocking optimistic transaction save
When the user submits a valid transaction create or edit from the transaction form without a caller-supplied post-persistence callback, the application SHALL apply the change to in-memory state immediately, close the transaction form without waiting for the Supabase network round-trip, and persist the mutation to Supabase asynchronously in the background.

#### Scenario: Creating a standard expense closes the form immediately
- **WHEN** the user enters a valid expense transaction and taps Save on a standard transaction form
- **THEN** the transaction appears in in-memory state immediately, the form closes without blocking on a loading spinner, and the Supabase insert completes in the background

#### Scenario: Editing an existing transaction closes the form immediately
- **WHEN** the user modifies an existing transaction and taps Save
- **THEN** the updated transaction replaces the previous entry in memory immediately, the form closes promptly, and the Supabase update executes in the background

#### Scenario: Invalid input still blocks submission before optimistic state changes
- **WHEN** the user submits a transaction with a missing account, non-positive or non-finite amount, invalid adjustment difference, or invalid currency conversion
- **THEN** validation fails synchronously, the form stays open with a validation message, and neither in-memory state nor Supabase is mutated

### Requirement: Automatic rollback and root-level error notification on background save failure
If a background Supabase write for an optimistically saved transaction fails (including network offline, timeout, or server constraint error), the application SHALL revert the in-memory transaction list to its pre-mutation state and display a visible error notification to the user even though the transaction form is already closed.

#### Scenario: Failed background insert rolls back and notifies the user
- **WHEN** an optimistic transaction create fails to persist to Supabase (e.g., network disconnected or request timed out)
- **THEN** the optimistically added transaction is removed from in-memory state, listeners are notified so balances and lists revert, and an error SnackBar is shown via the root scaffold messenger

#### Scenario: Failed background update restores previous transaction values
- **WHEN** an optimistic transaction edit fails to persist to Supabase
- **THEN** the original transaction record is restored at its prior state in memory and an error SnackBar is shown to the user

#### Scenario: Local cache is not polluted by rolled-back writes
- **WHEN** a background transaction write fails and rolls back
- **THEN** the startup cache is not written with the failed transaction

### Requirement: Safe persistence confirmation for post-save callback callers
When a caller opens the transaction form with an `onSaved` callback that depends on the transaction existing in Supabase (such as linking a recurring occurrence to the created transaction ID), the transaction form SHALL await persistence completion before invoking `onSaved` and closing, or roll back and surface the error inline if persistence fails.

#### Scenario: Recurring occurrence linkage waits for confirmed transaction persistence
- **WHEN** the transaction form is opened with an `onSaved` callback and the user taps Save
- **THEN** the form waits for Supabase persistence to succeed before calling `onSaved(tx.id)` and closing, and if persistence fails it remains open and displays the error without invoking `onSaved`
