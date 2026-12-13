# Design

## Context

See `proposal.md` for motivation. Today `money_vibe` already includes `openspec/`, `AGENTS.md`, `docs/design.md`, `tool/check_design.sh`, and 69 passing unit tests under `test/`. However, verification commands are split, CI is absent, `AGENTS.md` discourages unit tests unless explicitly requested, `openspec/config.yaml` is commented out, and `README.md` does not surface the spec-driven AI workflow.

## Goals / Non-Goals

**Goals:**
- Unify local and CI verification behind one single script (`tool/verify.sh`) so there is zero drift between what an AI agent runs locally and what GitHub Actions enforces.
- Enable pragmatic, risk-based testing and verification rules in `AGENTS.md` and `openspec/config.yaml`.
- Package the repository front page (`README.md` in Thai + `README.en.md` in English) so reviewers understand the Spec-Driven AI Engineering workflow and can click directly to real evidence in the repo.

**Non-Goals:**
- Tightening `analysis_options.yaml` lint rules beyond `flutter_lints` (kept out of scope so CI passes immediately without touching unrelated Dart files).
- Automating GitHub repository visibility changes or merging branches.
- Building new application features or changing Supabase schemas.

## Decisions

### Decision 1: Single shared entrypoint (`tool/verify.sh`) for local runs and CI
- **Choice**: Create `tool/verify.sh` executing four steps in sequence (`dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `./tool/check_design.sh`, `flutter test`) and invoke `./tool/verify.sh` directly from `.github/workflows/ci.yml`.
- **Rationale**: Prevents local-vs-CI divergence, makes agent pre-completion instructions trivial to follow and audit, and gives portfolio reviewers one concrete file to inspect.
- **Alternatives considered**: Duplicating the four commands directly inside `.github/workflows/ci.yml` and `AGENTS.md`. Rejected because future checks added to one place easily get missed in the other.

### Decision 2: Non-mutating format check in `tool/verify.sh`
- **Choice**: Use `dart format --output=none --set-exit-if-changed .` inside `tool/verify.sh` rather than `dart format .`.
- **Rationale**: Verification gates must be read-only and fail when unformatted code is committed or left behind, especially in CI. Developers and AI agents still run `dart format .` to fix formatting before running `./tool/verify.sh`.
- **Alternatives considered**: Auto-formatting in `tool/verify.sh`. Rejected because CI would silently pass unformatted commits instead of catching them.

### Decision 3: GitHub Actions configuration on `ubuntu-latest`
- **Choice**: Use `actions/checkout` and `subosito/flutter-action` (stable channel compatible with `pubspec.yaml` `sdk: ^3.10.0`, with `cache: true`), running on `push` to `main` and `openspec` and `pull_request` to `main`.
- **Rationale**: Fast, standard Flutter CI setup requiring no Supabase secrets because existing unit tests run locally without live backend credentials, and `./tool/check_design.sh` uses standard `bash`, `grep`, `awk`, and `find`.
- **Alternatives considered**: macOS runner for iOS checks. Rejected for routine PR/push CI due to slower startup and higher runner cost when no native iOS build is needed for the verification gate.

### Decision 4: Keep `analysis_options.yaml` at `flutter_lints` for now
- **Choice**: Do not add stricter analyzer rules in this change.
- **Rationale**: `flutter analyze` currently reports 0 issues. Keeping the baseline guarantees immediate green CI while delivering the workflow/CI/documentation refactor cleanly; stricter lints can be proposed in a dedicated follow-up change.

### Decision 5: Pragmatic risk-based test policy
- **Choice**: Require unit tests for business logic, services, providers, calculations, serialization, and edge cases; allow UI-only layout/styling tweaks to skip forced widget test boilerplate while still passing `./tool/verify.sh`.
- **Rationale**: Aligns with real-world engineering judgment—high test signal where bugs and financial math regressions happen, without slowing down visual polish with brittle widget tests.

### Decision 6: Bilingual showcase (`README.md` + `README.en.md`) and pre-public hygiene audit
- **Choice**: Keep `README.md` in Thai as the primary landing page with a top link to `README.en.md` (and reciprocal link back), plus include a manual pre-public hygiene task checking `docs/setup/*` and `docs/privacy/index.html` before switching repo visibility or merging `openspec` into `main`.
- **Rationale**: Matches the user's primary Thai audience while keeping the repo accessible to international interviewers, and ensures no personal/internal setup details are exposed if the repo is made public.

## Risks / Trade-offs

- **[Risk] CI fails on Flutter SDK version mismatch if `subosito/flutter-action` resolves an older Dart SDK than `^3.10.0`** -> **Mitigation**: Pin/verify a Flutter `3.x` stable version in `.github/workflows/ci.yml` that ships Dart `>=3.10.0` (e.g., matching the project's local Flutter toolchain).
- **[Risk] `README.md` CI badge URL shows "not found" until `.github/workflows/ci.yml` is pushed to GitHub** -> **Mitigation**: Point the badge URL directly to `SumetPH/money_vibe/actions/workflows/ci.yml`, which resolves automatically as soon as the workflow file is pushed and run.
- **[Risk] Relative links in `README.md` / `README.en.md` break if paths are mistyped** -> **Mitigation**: Include an explicit link verification task in `tasks.md` checking every referenced file path exists in the repo.
