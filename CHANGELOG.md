# Changelog

## Unreleased

- The launcher uses only the `Tools` folder made by the same build as the image.
  Each build writes one random ID into both. Other `Tools` folders are named on
  screen and not used; two drives with the same build's tools have to be reduced to
  one. Media from older builds is unchanged; after a rebuild, write the USB stick or
  VHD again. Tested with folders standing in for drives, not on booted media.
- Add `tests/GetUtility.Tests.ps1`, run by the Repository checks workflow: `Get-PnwcUtility.ps1`
  refuses a wrong hash, an existing file, a missing folder and an interrupted
  download with nothing left behind, and keeps a matching file. No network.
- Add `ROADMAP.md` and `TODO.md`: what is proven, what is not, and the next steps
  in order. Repository checks verify their layout.
- Repository checks now also fail when a source address in the builder's catalog
  differs from `data/tools.json`. No builder change.
- Add `Initialize-PnwcVmBench.ps1`: one-command VM bench host preparation (stage
  and re-verify the pinned bundle, create Source folders, capture the input
  manifest, run readiness, write a `.prep.json` record, print the exact
  `Build-PnwcVmIso.ps1` command). Never builds, mounts or replaces a reviewed
  manifest; exits 1 when readiness fails.
- Add `New-PnwcBenchFixture.ps1`: synthetic Default/RecordMode recovery source
  trees (nested, empty, large random file; junction and tilde-digit name for
  `-RecordUnsupported`) plus an independent SHA-256 list. Writes only to a new
  directory and refuses X:.
- `tests/BenchPrep.Tests.ps1` (Repository checks workflow): fixture contents and
  refusals, and prep step order, record contents, readiness failure, manifest
  and staging reuse refusals, tampered staging, staging inside the build root,
  all against stub steps. No download, ADK, build or VM.
- VMware handoff: one-command prep, merged pins, Recovery 1.2.0 checklist rows,
  record-mode and locked-file recovery tests, exits 0/10/20/40.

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
