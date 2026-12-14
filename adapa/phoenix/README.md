# ADAPA / PHOENIX Preflight v1.0.0
Windows native + portable Linux recovery payload, aligned with TWIN Sovereign Device OS.
## Windows (PowerShell 5.1+, no external dependency)
Run `powershell.exe -NoProfile -File .\phoenix.ps1` from a trusted local copy.
Default is audit only, no admin required (unavailable probes explicitly UNKNOWN).
Reports under %LOCALAPPDATA%\MatVerse\ADAPA\Phoenix. Do not publish reports: they can contain private machine information.
Modes:
- Audit: hardware, OS, CPU/RAM/GPU, storage/SMART provider, events, battery, startup, services, tasks, updates, security, network, devices, tool availability, temp preview.
- Thermal: `-Mode Thermal -Cooling base-on -Samples 300`; repeat same task with base-off from comparable initial temperature. No synthetic stress or fan control. GPU only; CPU temperature requires trusted sensor tooling.
- Adjust: elevated `-Mode Adjust -ConfirmChanges -BackupVerified`; only switch to Windows Balanced power scheme. Logs prior scheme before changing. No unconditional process killing.
- Rollback: elevated `-Mode Rollback -RollbackReceipt <receipt.json> -ConfirmChanges`; restores previous power scheme only, if current scheme matches.
- Repair: elevated `-Mode Repair -ConfirmChanges -BackupVerified` after verified external backup and review of gates. DISM RestoreHealth then SFC. May use Windows Update and may take substantial time; not fully reversible. Inspect output, reboot manually if necessary, rerun audit. No partition changes, driver install, service disabling, security downgrades or deletion.
15 GiB free space and 8 GiB RAM are conservative project thresholds, not universal Windows requirements. Storage provider unknown/error blocks adjustments and repair. Neither Healthy status nor preflight pass is a certificate of full device health. ADAPA runtime remains NOT_TESTED until real smoke test.
## Portable boot
Use an official verified Ubuntu/Debian live USB with Secure Boot supported where available. Follow distribution instructions to create media on an EMPTY USB (writing an image erases it). Keep script and reports on a separate writable data volume, or a supported persistent partition. Boot via firmware one-time boot menu; do not alter internal partition layout or mount Windows writable (especially hibernated/BitLocker). Run `bash phoenix-live.sh /path/to/report-volume`. Missing tools and permission failures are explicit. For SMART detailed reading, use the distribution's smartctl on the exact verified physical device; don't run long tests on a failing disk before backup. This is a portable payload, not an ISO/WinPE image. No runtime install at boot.
## Integration contract
ADAPA consumes receipt.json with sections, actions and readiness. HOLD forbids automatic maintenance. CONDITIONAL is review-required. PREFLIGHT_PASS permits only separate runtime smoke testing; never grants blanket authorization. Repair and rollback remain manual/explicit. Linux reports are separate and not yet schema-equivalent.
## Public preview status
Independent local-first preflight implementation. Public source preview; no personal logs or credentials. Hardware qualification, ADAPA runtime integration and a dedicated bootable ISO are not yet validated. Do not interpret this preview as a certified repair suite. Public visibility does not itself grant a redistribution license; repository licensing applies, if present.

## Distribution
Download the source from this public branch or use the CI artifact when available. Run the audit launcher after reviewing the source. Windows MSI packaging is a CI candidate, not a signed or certified release. No network service is started automatically.

## Existing Sober Machine corpus — workload recovery
The adapter imports the original six workload definitions and bounded command runner directly from `../../scripts/fix_failed_deployments.py`. No duplicate inventory. See [legacy runbook](../../docs/deployment_recovery.md).

From repository root:
```bash
python adapa/phoenix/workload_recovery.py
python adapa/phoenix/workload_recovery.py --app iqg
python -m unittest discover -s adapa/phoenix -p "test_*.py"
```
These plans/tests need no network or Docker build. Actual diagnosis requires a recent hashed Windows Audit receipt marked PREFLIGHT_PASS, git/docker, a disposable isolated builder without secrets, one selected workload and explicit `--execute --authorize-external-build --receipt PATH`. Hash is integrity only, not authenticity or host binding; the operator must ensure the receipt is from the same host. Build disables network for RUN steps; clone/base-image retrieval still uses external services. No existing directory is deleted, no original Dockerfile overwritten, no dependency guessed, no commit pushed. Source changes are manual review. Linux gate interoperability pending. See original runbook for historical techniques, not default operations.
