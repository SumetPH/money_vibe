# Tasks

## 1. Verification Gate & CI

- [ ] 1.1 Create executable `tool/verify.sh` (`chmod +x`) running `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `./tool/check_design.sh`, and `flutter test` with fail-fast error handling and pass/fail summary output; verify `./tool/verify.sh` exits `0` on the clean repo and exits non-zero when tested against an unformatted/failing case (restoring cleanly afterward).
- [ ] 1.2 Create `.github/workflows/ci.yml` triggering on `push` (`main`, `openspec`) and `pull_request` (`main`), setting up a Flutter SDK compatible with `pubspec.yaml` (`^3.10.0`), running `flutter pub get`, and invoking `./tool/verify.sh`; verify YAML syntax and workflow trigger/step definitions match `specs/automated-verification-gate/spec.md`.

## 2. Agent & OpenSpec Governance

- [ ] 2.1 Update `AGENTS.md` to replace the blanket unit-test restriction with the pragmatic risk-based testing policy (requiring unit tests for business logic, services, providers, calculations, serialization, and edge cases while allowing UI-only layout tweaks to rely on the verification gate) and update the pre-completion section to require `./tool/verify.sh`; verify no contradictory rules remain in `AGENTS.md`.
- [ ] 2.2 Configure `openspec/config.yaml` with active project context, artifact rules requiring edge cases in `specs` and test/verification tasks in `tasks`, and `operations.apply.guidance` requiring `./tool/verify.sh` to pass before completion; verify `openspec validate` / `openspec list --json` parses `openspec/config.yaml` without errors.

## 3. Bilingual Showcase Documentation

- [ ] 3.1 Update `README.md` (Thai primary) to remove the stray `abc` line, add the GitHub Actions CI badge (`SumetPH/money_vibe/actions/workflows/ci.yml`), add a top language link to `README.en.md`, document the AI + Spec-Driven Development workflow and Human-vs-AI ownership table, and link to `openspec/changes/archive/`, `AGENTS.md`, `docs/design.md`, `tool/check_design.sh`, `tool/verify.sh`, and `test/`; verify every referenced relative path exists in the repository.
- [ ] 3.2 Create `README.en.md` as the English counterpart covering project overview, tech stack, setup summary, quality-control commands, and the AI + Spec-Driven workflow showcase with a reciprocal top link to `README.md`; verify every referenced relative path exists in the repository.

## 4. Final Verification & Pre-Public Hygiene Check

- [ ] 4.1 Run `./tool/verify.sh` end-to-end and confirm all four checks (`dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `./tool/check_design.sh`, `flutter test`) exit `0`.
- [ ] 4.2 Audit `docs/setup/` and `docs/privacy/index.html` for any personal identifiers, private URLs, or internal tokens and record any manual action items (such as merging `openspec` into `main` or flipping GitHub repo visibility) for the user before publishing.

## Workflow follow-up

- Archive the change via `/openspec-archive-change` once implementation and review are complete.
