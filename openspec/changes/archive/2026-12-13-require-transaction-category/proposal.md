# Proposal

## Why
Uncategorized income and expenses leave gaps in category reports.

## What Changes
- Mark categories required for income and expenses in the transaction form.
- Keep incomplete creates and edits open with Thai feedback.

## Capabilities

### New Capabilities
- `transaction-form-validation` covers category selection before submission.

### Modified Capabilities
None.

## Impact
Reuse the existing selection row and SnackBar. Add enum and form tests.
No changes to recurring rules, persistence, Supabase schema, migrations or historical data.
