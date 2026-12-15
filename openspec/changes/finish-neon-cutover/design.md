## Context
Use the existing VS Code dev and prod paths and the existing Dart endpoint validator.
## Goals / Non-Goals
Support single-user builds without moving records or provisioning services.
## Decisions
Freeze the reviewed SQL output and keep the identity constraint in the same transaction. Validate public config before packaging.
## Risks / Trade-offs
Missing production config must fail closed. Test the schema on disposable PostgreSQL only.

Keep the existing initial-data-loading retry contract on Neon. Allow one retry for GET/HEAD inside the shared deadline. Never replay writes or retry authentication failures.
