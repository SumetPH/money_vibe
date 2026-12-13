# Spec Delta

## Purpose
Keep Money Vibe free of reinstall prompts across all platforms and distributions.

## ADDED Requirements

### Requirement: Disable reinstall prompts
The app SHALL hide reinstall settings and expiry badges and never schedule reinstall alerts.

#### Scenario: Any build
- **WHEN** a user launches any build online or offline with missing, malformed or expired reminder data
- **THEN** no reminder UI or permission prompt appears and no reinstall alert is scheduled

#### Scenario: Legacy iOS install
- **WHEN** an existing iOS reminder installation launches the updated app
- **THEN** the app cancels the legacy reminder and clears its badge while preserving recurring alerts

#### Scenario: Cleanup fails
- **WHEN** native cancellation fails
- **THEN** reminders remain disabled and cleanup can retry on next launch
