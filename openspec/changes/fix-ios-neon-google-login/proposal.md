## Why
The production Neon endpoint rejects the Auth host as the Google login origin. With a trusted callback it starts browser OAuth even when the app supplies an ID token.

## What Changes
- Complete the redirect and session verification in the iOS sign-in action.
- Preserve web, Android, account linking and existing user identities.

## Capabilities
### Modified Capabilities
- `neon-standalone` gains iOS Google session establishment.

## Impact
The iOS system authentication sheet, AuthProvider and NeonSession participate. Add service and provider tests. No schema, migration, dependency or custom UI changes.
