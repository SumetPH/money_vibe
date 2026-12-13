# spec-driven-agent-governance Specification

## Purpose

Defines enforceable AI agent rules and OpenSpec project configuration so every feature or bugfix follows spec-driven boundaries, captures edge cases, includes appropriate tests, and passes automated verification before completion.

## Requirements

### Requirement: Risk-based automated testing policy in AGENTS.md
`AGENTS.md` SHALL replace the blanket prohibition on proposing or writing unit tests with a pragmatic risk-based policy requiring unit tests to be added or updated alongside any change to business logic, services, providers, calculations, data serialization, or edge-case behavior, while allowing purely visual UI layout changes without logic edits to rely on the verification gate without redundant test boilerplate.

#### Scenario: Change modifies business logic or provider behavior
- **WHEN** an AI agent or developer implements or modifies a service, provider, calculation, or edge-case rule
- **THEN** `AGENTS.md` requires creating or updating corresponding tests under `test/` within the same change before finishing

#### Scenario: Change is strictly UI-only with zero business logic modification
- **WHEN** an AI agent performs a UI-only styling or layout adjustment that does not alter business logic, state transitions, or data behavior
- **THEN** `AGENTS.md` does not force redundant widget boilerplate tests, provided the full verification gate passes

### Requirement: Mandatory full verification hand-off in AGENTS.md
`AGENTS.md` SHALL require running `./tool/verify.sh` (or all four underlying checks: `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, `./tool/check_design.sh`, and `flutter test`) and confirming zero failures before reporting task completion.

#### Scenario: Agent completes a code change
- **WHEN** an AI agent finishes editing Dart code or project assets covered by the checks
- **THEN** the agent runs `dart format .` if needed and verifies `./tool/verify.sh` exits `0` before delivering the final response

### Requirement: Active OpenSpec governance in openspec/config.yaml
`openspec/config.yaml` SHALL define active project context, artifact rules requiring edge cases and failure scenarios in `specs`, test and verification tasks in `tasks` when behavior changes, and `operations.apply.guidance` instructing agents to run `./tool/verify.sh` and confirm all checks pass before completing an apply workflow.

#### Scenario: Spec and task artifacts generated under configured OpenSpec rules
- **WHEN** an agent reads `openspec/config.yaml` while drafting `specs` or `tasks`
- **THEN** the configuration directs the agent to specify edge-case scenarios in specs and include explicit test and verification tasks

#### Scenario: Apply operation verifies changes before completion
- **WHEN** an agent runs the OpenSpec apply workflow for a change
- **THEN** `operations.apply.guidance` instructs the agent to write/update tests per the risk-based policy and pass `./tool/verify.sh` before marking implementation complete
