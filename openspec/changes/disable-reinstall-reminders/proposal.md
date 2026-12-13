# Proposal

## Why
Sideloaded iOS builds still prompt users to reinstall after five days.

## What Changes
Disable reminders in every distribution and clear legacy iOS alerts on launch. Keep recurring alerts and app signing unchanged.

## Capabilities
### New Capabilities
- `reinstall-reminders` covers disabled reminders and upgrades.

### Modified Capabilities
None.

## Impact
Update configuration, notification services, release notes and unit tests. Existing UI visibility checks suffice. No Supabase changes.
