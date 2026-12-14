# sober-machine
Maquina soberana

## Deployment recovery

Use `scripts/fix_failed_deployments.py` to clone failed Kilo deployment repositories, reproduce Docker build failures, and prepare conservative local fixes for review. See `docs/deployment_recovery.md` for target apps, debug commands, and benchmarking guidance.

## ADAPA PHOENIX — public preview

The existing deployment recovery capability is now integrated with a local host preflight and portable Linux audit. Start with [ADAPA PHOENIX](adapa/phoenix/README.md). The default is audit or offline planning. For workload recovery, use the new adapter rather than invoking the legacy script on an existing worktree. The original Kilo inventory and runner are reused; source rewrites require manual review.

[CI and installer candidates](../../actions/workflows/adapa-phoenix-preflight.yml). This is a public source preview, not a certified production release.
