# Design

## Context
Debt operations support optional categories. Both save paths share form validation.

## Goals / Non-Goals
Require categories for income and expenses on create and edit. Leave storage and recurring rules unchanged.

## Decisions
Use TransactionType.requiresCategory separately from supportsCategory. Resolve the selection from the current picker options so a stale ID cannot bypass the visible field. Validate before dispatch and reuse the existing row and SnackBar.

## Risks / Trade-offs
A missing category blocks legacy edits until the user selects a valid replacement. Keep inputs intact and test the type switch and retry paths.
