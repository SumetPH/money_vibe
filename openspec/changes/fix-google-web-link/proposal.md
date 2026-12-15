## Why
The web link-social redirect fails at the Neon callback with state_mismatch even when Google returns the original state.

## What Changes
Use the Google Identity Services button for explicit web account linking. Verify the resulting linked methods before showing success. Keep existing sign-in, mobile and unlink flows.

## Capabilities
### New Capabilities
- `google-account-linking`: explicit linking in web settings.

## Impact
Flutter settings sheet, auth provider, web plugin dependency and tests. No database or migration changes. No automatic linking.
