## Context
Google accounts may have no credential.
## Goals / Non-Goals
Reuse password recovery without changing Google linking or adding a backend.
## Decisions
Use the signed-in email, submit the code through the existing OTP screen and refresh linked methods after success.
## Risks / Trade-offs
Delivery depends on Neon email configuration. Keep failures retryable.
