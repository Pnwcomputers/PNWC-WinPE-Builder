# Changelog

## Unreleased

- Verify pinned candidates end to end. `Test-PnwcPinnedCheckouts` proves that each
  sibling checkout's `HEAD` is the commit in `data/pnwc-release-lock.json`, and
  that every locked SHA-256 matches the committed blob (`git cat-file`, raw bytes).
  The ecosystem suite now runs it first, so drift between workflow refs and the
  lock fails CI. Disposable local-git fixtures cover match, wrong hash, wrong
  commit, missing checkout and uncommitted edits.
- Re-pin candidates to SystemTester `2f6de1f` (Recovery 1.2.0 crash/boot evidence)
  and Fix-DriveAccess `b497412` (verified recovery 1.1.0 `-RecordUnsupported`).
  Re-pinned after merge to SystemTester `c68406e` and Fix-DriveAccess `edc0ddb`
  (main); locked file bytes are identical to the pre-merge heads.
- Operations manual: new offline evidence, record-mode recovery exits 0/10/20/40,
  pin verification and the local `-AllowUnpinnedCheckouts` switch.
- No ADK build, VM or physical WinPE boot, or physical recovery was performed.

## 0.1.0-alpha.1 - 2026-11-23

- Initial public source release derived from the supplied PNWC WinPE build script.
- Added setup instructions, input examples, upstream inventory, licensing boundaries, contribution/security policies, and automated source checks.
- Added explicit disk-write safeguards, managed build-directory checks, HTTPS-only downloads, and opt-in execution of third-party preparation tools.
- Removed automatic PassMark host installation/uninstallation and stress/benchmark workflows from the WinPE project.
- Removed automatic Sysinternals EULA acceptance and arbitrary-drive log destination discovery.
- Linked the deployment/recovery workflow to the Ultimate Cybersecurity Master Guide.

This release has not completed full ADK, VM boot, physical USB/VHD, or per-tool compatibility testing. Source checks do not establish operational readiness.
