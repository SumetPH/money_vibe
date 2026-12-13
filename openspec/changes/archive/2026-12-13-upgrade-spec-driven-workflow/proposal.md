# Proposal

## Why

`money_vibe` already has a solid engineering foundation—including `openspec/`, `AGENTS.md`, `docs/design.md`, `tool/check_design.sh`, 69 passing unit tests, and clean conventional commits—but four gaps prevent it from operating and showcasing clearly as a disciplined AI Agent + Spec-Driven Development project:

1. `AGENTS.md` currently prohibits proposing or writing unit tests unless explicitly instructed and only requires `dart format .` plus `tool/check_design.sh` before hand-off, leaving out `flutter analyze` and `flutter test`.
2. `openspec/config.yaml` is empty/commented out and does not enforce edge-case scenarios in specs, test/verification tasks, or running a full verification gate before completing `apply`.
3. There is no single unified verification script (`tool/verify.sh`) or GitHub Actions CI workflow (`.github/workflows/ci.yml`) to enforce quality gates automatically on push and pull requests.
4. `README.md` contains a stray placeholder (`abc`), lacks an explanation of the Spec-Driven AI workflow and Human-vs-AI ownership split, and has no English counterpart (`README.en.md`) for broader portfolio/interview audiences.

## What Changes

- Add a unified local verification script (`tool/verify.sh`) and GitHub Actions CI workflow (`.github/workflows/ci.yml`) executing format checking (`dart format --output=none --set-exit-if-changed .`), static analysis (`flutter analyze`), design-system governance checks (`./tool/check_design.sh`), and unit/widget tests (`flutter test`).
- Update `AGENTS.md` and configure `openspec/config.yaml` with a pragmatic risk-based testing policy (requiring unit tests for business logic, services, providers, calculations, and edge cases while letting UI-only changes rely on the full verification gate without redundant boilerplate tests) and mandatory pre-completion verification via `./tool/verify.sh`.
- Upgrade `README.md` (Thai primary) to remove the stray `abc` line, add a GitHub Actions CI badge for `SumetPH/money_vibe`, add a top link to `README.en.md`, document the AI + Spec-Driven Development workflow and Human-vs-AI responsibility split, and link directly to real proof artifacts (`openspec/changes/archive/`, `AGENTS.md`, `docs/design.md`, `tool/check_design.sh`, `tool/verify.sh`, `test/`).
- Add `README.en.md` as the English counterpart covering the project overview, tech stack, setup summary, and AI + Spec-Driven Engineering Workflow showcase with a reciprocal link back to `README.md`.

### Out of Scope

- Tightening `analysis_options.yaml` beyond the existing `flutter_lints` configuration (deferred to a separate change to avoid unrelated code churn across `lib/`).
- Modifying existing Flutter application features, UI screens, or Supabase database schemas.
- Automatically changing GitHub repository visibility or merging branches (`openspec` into `main`).

## Capabilities

### New Capabilities
- `automated-verification-gate`: Unified local and GitHub Actions CI verification pipeline running formatting, static analysis, design-system checks, and Flutter tests with fail-fast exit codes.
- `spec-driven-agent-governance`: Risk-based unit testing rules, mandatory verification hand-off checks in `AGENTS.md`, and active OpenSpec project rules/apply guidance in `openspec/config.yaml`.
- `showcase-workflow-documentation`: Bilingual Thai-primary (`README.md`) and English (`README.en.md`) documentation presenting the Spec-Driven AI workflow, Human-vs-AI boundaries, CI status badge, and direct links to verifiable repository artifacts.

### Modified Capabilities
<!-- None: existing capabilities (initial-data-loading, local-startup-cache) are unaffected. -->

## Impact

- `tool/verify.sh` (new executable verification entrypoint)
- `.github/workflows/ci.yml` (new GitHub Actions CI pipeline)
- `AGENTS.md` (updated testing policy and pre-completion verification commands)
- `openspec/config.yaml` (active context, artifact rules, and apply guidance)
- `README.md` (cleaned up and upgraded Thai showcase documentation)
- `README.en.md` (new English counterpart documentation)
