## Why

Money Vibe observed 40–43 s gateway durations across multiple endpoints after idle. A controlled workload can measure Neon as a migration candidate without moving financial records.

## What Changes

Add an isolated synthetic PostgreSQL dataset and a concurrent Data API probe with repeatable idle and warm runs. Include setup, interpretation and migration guidance. No production cutover, user export, app configuration, UI or Supabase migration changes.

## Capabilities

### New Capabilities
- `neon-startup-benchmark`: measure concurrent reads on an isolated Neon database.

### Modified Capabilities

None.

## Impact

Developer tools, PostgreSQL test scripts, docs and unit tests only. The Flutter application continues to use Supabase.
