## Context
The observed link-social response goes directly to Google, unlike the Neon sign-in initializer. The reason for the failed server state check is unconfirmed.
## Goals / Non-Goals
Keep the active UUID and use Neon token verification. Leave regular login and mobile unchanged.
## Decisions
Use the existing Flutter Google plugin and shared settings sheet. Subscribe only while open and pass the ID token in memory to link-social. Check the current account before sending and refresh list-accounts before reporting success.
## Risks / Trade-offs
The web client must authorize the app origin. Cancellation or a failed verification must not report success. No token logging or persistence.
