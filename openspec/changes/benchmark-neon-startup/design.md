## Context
The original idle incident affected both authentication and REST requests. This benchmark isolates REST latency.

## Goals / Non-Goals
Measure the REST portion independently. Leave production data, Flutter providers and routing untouched. No claim of feature parity or identical network paths.

## Decisions
Use isolated prefixed tables, synthetic rows and authenticated select policies. A standalone Dart CLI reads the Neon Data API with an end-user JWT. Compare eleven observed REST datasets and a twelfth accounts read in place of provider-specific Auth. Keep idle and warm invocations separate so scheduling does not wake compute.

## Risks / Trade-offs
Fixture sizes and CLI networking differ from browser traffic. Record failed reads and enforce deadlines through response consumption. Test RLS with simulated subjects locally. Cloud latency, JWT validation and free-tier availability require a separate sandbox run.
