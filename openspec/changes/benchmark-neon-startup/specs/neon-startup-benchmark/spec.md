## Purpose

Measure startup read latency after idle on a disposable Neon project with synthetic per-user fixtures.

## ADDED Requirements

### Requirement: Isolated startup workload
The benchmark SHALL run twelve concurrent authenticated reads, with per-request timings and status, total wall time, and no automatic retry or credential output.

#### Scenario: Valid fixture
- **WHEN** a configured run returns each expected row count
- **THEN** report successful timings for every dataset and the batch

#### Scenario: Invalid configuration
- **WHEN** a token is missing or the target is outside Neon Data API
- **THEN** fail before issuing any requests

#### Scenario: Network or data failure
- **WHEN** a read times out, fails, or returns malformed, empty or incomplete data
- **THEN** mark the run unsuccessful while retaining other results

### Requirement: Synthetic row isolation
The fixture SHALL expose only the signed-in subject's rows for reading, without modifying production tables or runtime settings.

#### Scenario: Two subjects
- **WHEN** a second user queries the same fixture or attempts a write
- **THEN** the first user's rows remain invisible and the write is denied
