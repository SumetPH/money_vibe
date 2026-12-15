## MODIFIED Requirements

### Requirement: Automatic rollback and root-level error notification on background save failure
If a background Neon write for an optimistically saved transaction fails (including network offline, timeout, or server constraint error), the application SHALL revert the in-memory transaction list to its pre-mutation state and display a visible error notification to the user even though the transaction form is already closed.

#### Scenario: Failed background insert rolls back and notifies the user
- **WHEN** an optimistic transaction create fails to persist to Neon (e.g., network disconnected or request timed out)
- **THEN** the optimistically added transaction is removed from in-memory state, listeners are notified so balances and lists revert, and an error SnackBar is shown via the root scaffold messenger

#### Scenario: Failed background update restores previous transaction values
- **WHEN** an optimistic transaction edit fails to persist to Neon
- **THEN** the original transaction record is restored at its prior state in memory and an error SnackBar is shown to the user

#### Scenario: Local cache is not polluted by rolled-back writes
- **WHEN** a background transaction write fails and rolls back
- **THEN** the next session loads confirmed transactions from Neon and excludes the failed change
