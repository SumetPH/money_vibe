#!/usr/bin/env bash
# Unified local and CI verification gate for Money Vibe.
# Runs non-mutating formatting check, static analysis, design-system governance,
# and automated tests in fail-fast order.
set -euo pipefail
cd "$(dirname "$0")/.."

TOTAL_STEPS=4
PASSED_STEPS=0

run_step() {
  local step_num=$1
  local label=$2
  shift 2

  echo ""
  echo "==> [$step_num/$TOTAL_STEPS] $label"
  local exit_code=0
  "$@" || exit_code=$?
  if [[ $exit_code -eq 0 ]]; then
    PASSED_STEPS=$((PASSED_STEPS + 1))
    echo "✓ [$step_num/$TOTAL_STEPS] $label passed"
  else
    echo ""
    echo "✗ Verification FAILED at step $step_num/$TOTAL_STEPS: $label (exit code $exit_code)"
    echo "  Passed before failure: $PASSED_STEPS/$TOTAL_STEPS"
    if [[ $step_num -eq 1 ]]; then
      echo "  Hint: run 'dart format .' to fix formatting issues."
    fi
    exit "$exit_code"
  fi
}

run_step 1 "Dart formatting check" dart format --output=none --set-exit-if-changed .
run_step 2 "Flutter static analysis" flutter analyze
run_step 3 "Design-system checks" ./tool/check_design.sh
run_step 4 "Flutter tests" flutter test

echo ""
echo "✓ Verification PASSED ($PASSED_STEPS/$TOTAL_STEPS checks passed)"
