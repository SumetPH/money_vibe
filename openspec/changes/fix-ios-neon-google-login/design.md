## Context
The production endpoint returned INVALID_ORIGIN for the old request. A random IPv4 loopback port with an absolute callback returned an OAuth init URL and two spellings of the challenge cookie. The init URL redirected to Google.

## Goals / Non-Goals
Complete sign-in on iOS. Preserve other actions and avoid creating another identity on a linking error.

## Decisions
Use ASWebAuthenticationSession and an ephemeral loopback listener bound before sign-in. A random path binds the callback to the attempt. A custom app scheme would need a new trusted domain. Check the init URL, keep challenge cookies in memory, and send them only to the same Neon endpoint with the returned verifier. Accept a fresh session only after verifying user and cookie. Keep existing provider state and loading UI.

## Risks / Trade-offs
The callback requires a trusted loopback origin. Handle cancellation, timeout, wrong paths, stale attempts and account linking errors without logging credentials. Device testing is needed for the iOS presentation and real Google account.
