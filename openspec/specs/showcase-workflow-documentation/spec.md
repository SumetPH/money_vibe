# showcase-workflow-documentation Specification

## Purpose

Presents the repository as a clear, verifiable showcase of AI Agent + Spec-Driven Development with Thai-primary documentation and an English counterpart.

## Requirements

### Requirement: Thai-primary showcase README.md
`README.md` SHALL serve as the Thai-primary repository overview with placeholder text removed, a GitHub Actions CI status badge targeting `SumetPH/money_vibe`, a top language switcher link to `README.en.md`, and an AI + Spec-Driven Development workflow section with a Human-vs-AI responsibility breakdown.

#### Scenario: Reviewer inspects README.md on GitHub
- **WHEN** a hiring manager or engineer opens `README.md`
- **THEN** they see the CI status badge, a direct link to `README.en.md`, the `OpenSpec -> AI Implementation & Tests -> Automated Verification -> Human Review` workflow overview, and a Human-vs-AI ownership table without stray placeholder text (`abc`)

### Requirement: Verifiable artifact links in showcase documentation
`README.md` and `README.en.md` SHALL provide clickable relative links to real proof artifacts in the repository (`openspec/changes/archive/`, `AGENTS.md`, `docs/design.md`, `tool/check_design.sh`, `tool/verify.sh`, and `test/`).

#### Scenario: Reviewer clicks proof links from documentation
- **WHEN** a reader follows the workflow or verification links from `README.md` or `README.en.md`
- **THEN** every referenced relative path resolves to an existing file or directory in the repository

### Requirement: Reciprocal English showcase README.en.md
The repository SHALL include `README.en.md` providing the English counterpart of the project overview, tech stack, setup summary, quality-control commands, and AI + Spec-Driven Engineering Workflow showcase, with a top language switcher link back to `README.md`.

#### Scenario: International reviewer switches between Thai and English READMEs
- **WHEN** a reader clicks the English link at the top of `README.md` or the Thai link at the top of `README.en.md`
- **THEN** they navigate cleanly between `README.md` and `README.en.md` and see equivalent workflow and verification evidence
