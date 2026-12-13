# Design

## Context
Only iOS sideload builds scheduled reminders. The OS can retain them across upgrades.

## Goals / Non-Goals
Hide installation status and badges and stop scheduling. Preserve unrelated notifications.

## Decisions
Disable the shared flag at startup and scheduling. Use the previous first-launch key to identify upgrades, cancel by ID and clear the badge before deleting the key. Existing Settings and navigation guards keep the design unchanged.

## Risks / Trade-offs
Badge clearing affects the whole app so limit it to legacy installs. Retry failed cleanup on a later launch. Cleanup requires opening the updated app.
