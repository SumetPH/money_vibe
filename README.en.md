# Money Vibe

[![CI](https://github.com/SumetPH/money_vibe/actions/workflows/ci.yml/badge.svg)](https://github.com/SumetPH/money_vibe/actions/workflows/ci.yml)

[ภาษาไทย](README.md) | **English**

Money Vibe is a personal finance Flutter application designed to be simple yet powerful, built on an **Online-First (PostgreSQL)** architecture for real-time multi-device sync and comprehensive investment portfolio tracking. The repository follows a disciplined **AI + Spec-Driven Development** workflow with explicit governance rules, design-system checks, and an automated verification gate.

## Key Features

- **Cloud-First Architecture**: Automatic cross-device sync backed by Supabase or Neon
- **Financial Tracking**: Manage cash, bank accounts, and credit cards
- **Smart Transactions**: Income/expense logging with transfers and credit card/debt repayments
- **Portfolio & Stocks**: Automated US stock pricing (Finnhub with user-provided API key) and manual price tracking for Thai stock portfolios
- **Recurring Transactions**: Scheduled recurring transactions (daily, weekly, monthly) with local reminders
- **Budgeting**: Category-based budgets with near-limit notifications
- **Visual Statistics**: Interactive charts and clear financial summaries
- **Data Portability**: Import and export financial records via CSV
- **Dark Mode Native**: Full Light and Dark Mode support governed by shared theme tokens
- **Multi-Platform**: Supports Android, iOS, Web, macOS, Linux, and Windows

## Tech Stack

- **Framework**: Flutter / Dart (`sdk: ^3.10.0`)
- **State Management**: Provider
- **Architecture**: Repository Pattern (Cloud-First)
- **Database & Auth**: Supabase by default, with [optional Neon financial storage](docs/setup/NEON_SETUP.md) and Supabase Auth
- **Navigation**: GoRouter
- **Storage**: Shared Preferences (User Preferences), Secure Storage (API keys) & Supabase Storage (Icons/Logos)
- **Charts**: fl_chart
- **Exchange Rate**: Frankfurter (ECB)

## AI + Spec-Driven Engineering Workflow

This repository pairs AI coding agents with **OpenSpec** so every feature and non-trivial change starts from clear boundaries, specifies edge cases up front, and passes an identical verification gate locally and in GitHub Actions CI.

```text
OpenSpec (Proposal / Specs / Design / Tasks)
   -> AI Implementation & Risk-Based Tests
   -> Automated Verification Gate (./tool/verify.sh)
   -> Human Review & Merge
```

1. **OpenSpec (`Proposal / Specs / Design / Tasks`)**: Defines intent, explicit scope/non-goals, observable requirements with edge-case scenarios, architectural decisions, and ordered implementation tasks before editing code.
2. **AI Implementation & Risk-Based Tests**: AI agents implement tasks under [`AGENTS.md`](AGENTS.md) and [`docs/design.md`](docs/design.md), adding or updating unit tests in [`test/`](test/) for business logic, services, `Provider` state, calculations, serialization, and edge cases.
3. **Automated Verification Gate**: Runs [`tool/verify.sh`](tool/verify.sh) in fail-fast order locally and in [`.github/workflows/ci.yml`](.github/workflows/ci.yml).
4. **Human Review & Merge**: The maintainer inspects the spec, diff, and test output, then approves merging and archiving.

### Choosing the Right Lane (Spec-Driven vs Fast Path)

| Lane | When to Use | Required Checks |
| --- | --- | --- |
| **Spec-Driven (`OpenSpec`)** | New features, behavior/contract changes, cross-layer refactors, or work with complex edge cases/architectural trade-offs | Proposal/Specs/Design/Tasks + Risk-Based Tests + `./tool/verify.sh` |
| **Fast Path (No OpenSpec overhead)** | Small, well-defined bug fixes/hotfixes, typos, minor UI/spacing tweaks, or small doc updates | Regression test (for logic fixes), compatible with existing `openspec/specs/` + `./tool/verify.sh` |

### Human vs AI Ownership

| Area | Human Maintainer | AI Agent |
| --- | --- | --- |
| Product Direction & Architecture | Sets goals, approves scope and core architectural trade-offs | Proposes options, documents impact and risks in design |
| Proposal, Specs, Design & Tasks | Reviews scope and approves plans before/after execution | Authors OpenSpec artifacts including edge-case scenarios |
| Implementation & Risk-Based Tests | Validates domain correctness and user experience | Implements changes per `AGENTS.md` and adds unit tests for logic/edge cases |
| Quality & Design Governance | Owns rules in `AGENTS.md` and `docs/design.md` | Formats code (`dart format .`) and passes `./tool/verify.sh` before hand-off |
| PR Review, Merge, Secrets & Release | Performs final review, merges branches, manages credentials and releases | Never alters repo visibility/secrets or bypasses verification gates |

### Verifiable Repository Artifacts

- [`openspec/changes/archive/`](openspec/changes/archive/) — Archived OpenSpec changes with proposals, delta specs, designs, and completed task checklists
- [`AGENTS.md`](AGENTS.md) — Central governance rules for developers and AI agents, including the risk-based testing policy
- [`openspec/config.yaml`](openspec/config.yaml) — Active OpenSpec project context, artifact rules, and apply/archive guidance
- [`docs/design.md`](docs/design.md) — Source of truth for UI patterns, shared widgets, and `AppColors` tokens
- [`tool/check_design.sh`](tool/check_design.sh) — Design-system check preventing duplicate UI primitives and enforcing the 800-line screen cap
- [`tool/verify.sh`](tool/verify.sh) — Shared local and CI verification script running format, analyzer, design, and test checks
- [`.github/workflows/ci.yml`](.github/workflows/ci.yml) — GitHub Actions CI workflow invoking `./tool/verify.sh` on push and pull requests
- [`test/`](test/) — Automated unit test suite (69 test cases) covering `SyncProvider`, startup cache, cash-flow forecasting, credit card billing, exchange rates, and notifications

## Getting Started

### Prerequisites

- Flutter SDK `^3.10.0`
- A Supabase project (URL & Anon Key) for `config/dev.json` and `config/prod.json`
- Finnhub API Key (for live US stock quotes)

### Setup

1. **Install Dependencies**:
   ```bash
   flutter pub get
   ```

2. **Supabase Setup**:
   - Create a project in the Supabase Dashboard.
   - Apply the schema using Supabase CLI: `supabase link --project-ref <project-ref>` then `supabase db push`.
   - Create local config files from the templates:
     ```bash
     cp config/dev.example.json config/dev.json
     cp config/prod.example.json config/prod.json
     ```
   - Fill in `SUPABASE_URL` and `SUPABASE_ANON_KEY` (anon/public key only; never embed a service role key).
   - See [SUPABASE_SETUP.md](docs/setup/SUPABASE_SETUP.md) for detailed instructions.

3. **Run App**:
   - For Neon, follow [app setup](docs/setup/NEON_SETUP.md), [data transfer](docs/neon-migration.md) or [latency testing](docs/neon.md). These guides are in Thai.
   - Launch with your environment config, e.g. `flutter run --flavor dev --dart-define-from-file=config/dev.json` (Android/iOS require matching `--flavor dev|prod`; web does not).
   - Sign up or sign in to begin using the app.

## Common Commands

### Quality Control

Format Dart code and run the unified verification gate shared with CI:

```bash
dart format .     # Format Dart files before verification
./tool/verify.sh  # Run all 4 verification checks in fail-fast order
```

The four stages executed by [`tool/verify.sh`](tool/verify.sh):

```bash
dart format --output=none --set-exit-if-changed .  # Non-mutating format verification
flutter analyze                                    # Static analysis
./tool/check_design.sh                             # Design-system & screen-size checks
flutter test                                       # Unit and widget tests
```

### Build Scripts

Platform build scripts are available under `scripts/`:

```bash
./scripts/build_android.sh           # Build Android APK
./scripts/build_ipa.sh               # Build iOS IPA
./scripts/build_store.sh android prod # Build Store release (Android/iOS)
./scripts/install_web.sh             # Build Web App
```

## Development Standards

- **Dark Mode**: All UI components must support both Light and Dark Mode per [`docs/design.md`](docs/design.md).
- **Coloring**: Use `AppColors` tokens only; no hard-coded hex colors.
- **DateTime**: Store and compute dates in local device time (ISO8601 without manual timezone shifting).
- **No SQLite**: Financial data lives on Supabase or Neon with separate local startup snapshots.
- **Risk-Based Testing & Verification**: Add or update unit tests in [`test/`](test/) when modifying business logic, services, providers, calculations, serialization, or edge cases, and ensure `./tool/verify.sh` exits `0` before hand-off.

See [`AGENTS.md`](AGENTS.md) for full engineering guidelines.

## Related Documentation

- [README.md](README.md) - เอกสารภาพรวมโปรเจกต์ภาษาไทย (Thai Primary)
- [AGENTS.md](AGENTS.md) - Engineering & AI Agent Governance
- [design.md](docs/design.md) - Design System & Shared Widgets
- [SUPABASE_SETUP.md](docs/setup/SUPABASE_SETUP.md) - Cloud Setup Guide
- [GOOGLE_AUTH_SETUP.md](docs/setup/GOOGLE_AUTH_SETUP.md) - Google Sign-In, OTP, and dev/prod Auth Setup
- [IOS_IPA_ALTSTORE.md](docs/setup/IOS_IPA_ALTSTORE.md) - iOS IPA Build Guide (AltStore)

---
*Money Vibe - Your personal finance, perfectly in sync.*
