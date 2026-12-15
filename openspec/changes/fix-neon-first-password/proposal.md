## Why
The Settings client calls a server-only password setter and gets HTTP 404.
## What Changes
Use email OTP for first-time passwords and preserve password changes.
## Capabilities
### Modified Capabilities
- neon-standalone
## Impact
Flutter Settings, authentication provider and tests. Requires Neon email OTP.
