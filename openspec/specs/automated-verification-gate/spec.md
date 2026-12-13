# automated-verification-gate Specification

## Purpose

Provides a unified local and CI verification gate so formatting, static analysis, design-system compliance, and automated tests run identically on developer machines, AI agent runs, and pull requests.

## Requirements

### Requirement: Unified local verification script
The project SHALL provide an executable verification script at `tool/verify.sh` that runs formatting verification (`dart format --output=none --set-exit-if-changed .`), static analysis (`flutter analyze`), design-system governance (`./tool/check_design.sh`), and automated tests (`flutter test`) in sequence, stopping immediately with a non-zero exit code when any stage fails and printing a clear pass/fail summary.

#### Scenario: Clean codebase passes all verification stages
- **WHEN** a developer or AI agent runs `./tool/verify.sh` on a properly formatted codebase with no analyzer issues, no design-check violations, and passing tests
- **THEN** all four verification stages execute in order and the script exits with code `0` and prints a pass summary

#### Scenario: Unformatted Dart file fails verification without mutating working tree
- **WHEN** any tracked Dart file violates `dart format` rules and `./tool/verify.sh` runs
- **THEN** the formatting check fails with a non-zero exit code without rewriting files on disk, and subsequent stages do not report an overall pass

#### Scenario: Design-system violation fails verification
- **WHEN** a screen or widget violates `./tool/check_design.sh` (such as a hardcoded `Color(0x...)` or screen exceeding 800 lines) and `./tool/verify.sh` runs
- **THEN** the script fails at the design-check stage with a non-zero exit code

#### Scenario: Failing unit test fails verification
- **WHEN** any test executed by `flutter test` fails and `./tool/verify.sh` runs
- **THEN** the script exits with a non-zero exit code and surfaces the failing test output

### Requirement: GitHub Actions continuous integration pipeline
The repository SHALL include a GitHub Actions workflow at `.github/workflows/ci.yml` that triggers on pushes to `main` and `openspec` branches as well as pull requests targeting `main`, installs a Flutter SDK compatible with `pubspec.yaml` (`sdk: ^3.10.0`), runs `flutter pub get`, and executes `./tool/verify.sh`.

#### Scenario: Push or pull request runs the shared verification gate
- **WHEN** a commit is pushed to `main` or `openspec`, or a pull request targets `main`
- **THEN** GitHub Actions runs `flutter pub get` followed by `./tool/verify.sh`, failing the workflow job if any check exits non-zero
